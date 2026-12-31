import AppKit
import Observation

enum LibraryPresentation: String { case list, columns }

enum LibraryExportFocus: Equatable {
	case sidebar(Location?)
	case row(URL)
}

enum LibrarySheet: Identifiable {
	case document(URL), folder(URL), rename(URL), move([URL]), export(URL), wordCount(URL), language(URL), folderCount(URL)
	case compilation(CompilationSelection)

	var id: String {
		if case .compilation(let selection) = self { return "compilation:" + selection.directory.path }
		return String(describing: self)
	}
}

@MainActor @Observable final class DocumentStore {
	private(set) var storage: DocumentStorage
	private(set) var metadata: DocumentLibraryMetadataStore
	private var fileDetails: [URL: Document] = [:]
	private var cloudDetails: [URL: Document] = [:]
	@ObservationIgnored private var needsCloudRescan = false
	private var positions: EditorPositionStore
	let local: DocumentStorage
	private(set) var cloudStorage: DocumentStorage?
	private let defaults: UserDefaults
	private let monitor = ICloudDocumentMonitor()
	private let cloudAccess: CloudLibraryAccess
	private(set) var cloudEnabled: Bool
	@ObservationIgnored private var cloudIdentity: (any NSObjectProtocol)?
	@ObservationIgnored private var connectedRoot: URL?
	@ObservationIgnored private var retry: Task<Void, Never>?
	@ObservationIgnored private var retrySeconds = 1
	@ObservationIgnored private var cloudRevision = 0
	@ObservationIgnored private var monitoring = false
	@ObservationIgnored private var resumeLocation: (location: Location, selection: Set<URL>, search: String)?
	@ObservationIgnored private var fallbackLocation: (location: Location, selection: Set<URL>, search: String)?
	private var restored = false
	private(set) var working = false
	private(set) var disconnected = false
	private(set) var remoteOnly = Set<URL>()
	var storageStatus: String?
	let presentationStyles: PresentationStyleStore
	private var stylesheets: StylesheetLibrary?

	func attachStylesheets(_ library: StylesheetLibrary) {
		stylesheets = library
		library.suspend()
		library.available = { [weak self] in
			guard let self else { return false }
			guard storage.cloud else { return true }
			guard let cloudIdentity else { return cloudStorage != nil }
			guard let current = cloudAccess.identity() else { return false }
			return cloudIdentity.isEqual(current)
		}
	}

	private func connectStyles() async {
		let destination = storage
		await stylesheets?.connect(to: destination)
		guard root == destination.root else { return }
		await presentationStyles.connect(to: root)
	}
	let editorSessions: EditorSessionManager
	var sessions: [EditorSession] { editorSessions.library.map(\.session) }
	@ObservationIgnored var presentEditor: ((EditorSession, DocumentOpeningPreference?) -> Void)?
	@ObservationIgnored var dismissEditor: ((EditorSession) -> Void)?
	@ObservationIgnored var updateTitle: ((EditorSession) -> Void)?
	private var pendingOpen: URL?
	private(set) var folders: [LibraryFolder] = []
	private(set) var documents: [URL] = [] {
		didSet {
			recentCache = nil
			listRevision &+= 1
		}
	}
	private(set) var deleted: [URL] = []
	private(set) var location: Location {
		didSet { listRevision &+= 1 }
	}
	private(set) var presentation: LibraryPresentation
	var showsColumns: Bool {
		if case .folder = location { return presentation == .columns }
		return false
	}

	func setPresentation(_ mode: LibraryPresentation) {
		guard mode != presentation, case .folder = location else { return }
		let items = orderedItems(selection, includeDescendants: true)
		presentation = mode
		defaults.set(mode.rawValue, forKey: "libraryPresentation")
		guard mode == .columns, let first = items.first else { return }
		// A browser selection belongs to one column. Prefer the current
		// folder, then the first selected branch in the visible list order.
		let parent = items.contains { $0.deletingLastPathComponent() == directory }
			? directory : first.deletingLastPathComponent()
		selectColumn(parent, items: items.filter { $0.deletingLastPathComponent() == parent })
	}

	func selectColumn(_ parent: URL, items: [URL]) {
		guard showsColumns, isRoot(parent) || (parent.hasDirectoryPath && containsItem(parent)) else { return }
		if parent != directory { navigate(.folder(parent)) }
		setSelection(Set(items))
	}

	// Each ancestor supplies one column. A search filters only the active one.
	var columnPath: [URL] {
		guard showsColumns else { return [] }
		guard let root = try? library(for: directory).root else { return [] }
		var path = [directory]
		while let last = path.last, last.path != root.path {
			guard last.pathComponents.starts(with: root.pathComponents) else { return [] }
			path.append(last.deletingLastPathComponent())
		}
		return path.reversed()
	}

	var displayedColumns: [URL] {
		var folders = columnPath
		if showsColumns, let selected, selected.hasDirectoryPath { folders.append(selected) }
		return folders
	}

	func columnSelection(in folder: URL) -> Set<URL> {
		if folder == directory { return selection }
		guard let child = columnPath.first(where: { $0.deletingLastPathComponent() == folder }) else { return [] }
		return [child]
	}

	func enterSelectedColumn() -> Bool {
		guard showsColumns, let selected, selected.hasDirectoryPath else { return false }
		activateItem(selected)
		select(visible.first)
		return true
	}

	var trashSelection: URL?
	var sheet: LibrarySheet?
	var permanentDeletion: URL?
	var failure: String?
	@ObservationIgnored private var searchIndex = DocumentSearchIndex()
	@ObservationIgnored private var searchTask: Task<Void, Never>?
	private var searchResults = Set<URL>() {
		didSet { listRevision &+= 1 }
	}
	// Cache only the current scope. Read the observed revisions even on cache
	// hits so the list keeps tracking changes without observing cache writes.
	private var listRevision = 0
	private var childrenByPath: [String: [URL]] = [:]
	private var folderCounts: [String: Int] = [:]
	var sidebarExpansion: Set<URL> = []
	var listExpansion: Set<URL> = []
	@ObservationIgnored private var prepared: (revision: Int, metadata: Int, opened: Int, sort: DocumentSort, filtering: Bool, files: [URL])?
	private(set) var searching = false
	var search = "" {
		didSet { updateSearch() }
	}
	var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

	private func updateSearch() {
		searchTask?.cancel()
		searchTask = nil
		let term = query
		searching = !term.isEmpty && !disconnected
		guard searching else {
			searchResults = []
			searchIndex = DocumentSearchIndex()
			setSelection(selection)
			return
		}

		// Keep the last completed results in place until the latest search
		// finishes so the list doesn't drop a selection between keystrokes.
		let index = searchIndex
		let sources = scopedItems.map { url in
			let file = document(for: url)
			return DocumentSearchIndex.Source(url: url, modified: file.modified, size: file.byteCount,
												local: !url.hasDirectoryPath && !remoteOnly.contains(url))
		}
		searchTask = Task { [weak self] in
			guard let (next, matches) = try? await index.search(term, in: sources),
					!Task.isCancelled, let self else { return }
			searchIndex = next
			searchResults = matches
			searching = false
			setSelection(selection.intersection(matches))
		}
	}

	func waitForSearch() async { await searchTask?.value }

	private(set) var selection: Set<URL> = []
	var selected: URL? { selection.count == 1 ? selection.first : nil }
	let clipboard = LibraryClipboard()
	@ObservationIgnored var transferCompleted: () -> Void = {}
	var selectedDocument: URL? {
		guard let selected, !selected.hasDirectoryPath else { return nil }
		return selected
	}
	var root: URL { storage.root }
	var directories: [URL] { locations.flatMap { location in
		[location.root] + folders.filter { location.contains($0.id) }.flatMap(\.flattened)
	} }

	var wordCountSheet: LibrarySheet? {
		guard location != .deleted else { return nil }
		if let selected, matches(selected) {
			return selected.hasDirectoryPath ? .folderCount(selected) : .wordCount(selected)
		}
		if selection.isEmpty, case .folder(let folder) = location { return .folderCount(folder) }
		return nil
	}

	func setLanguage(_ tag: String, for url: URL) {
		if let session = session(for: url) {
			session.setLanguage(tag)
		} else if containsItem(url) {
			metadata.setLanguage(tag, for: url)
		}
	}

	func exportTarget(focus: LibraryExportFocus?) -> URL? {
		guard sheet == nil, !working, !disconnected else { return nil }
		if case .sidebar(let location) = focus {
			guard case .folder(let folder) = location else { return nil }
			return folder
		}
		guard location != .deleted, selection.count <= 1 else { return nil }
		if case .row(let row) = focus, let target = openTargets(focusedRow: row).first {
			return target
		}
		if let selected { return matches(selected) ? selected : nil }
		if case .folder(let folder) = location { return folder }
		return nil
	}

	func presentExport(focus: LibraryExportFocus?) {
		guard let target = exportTarget(focus: focus) else { return }
		if target.hasDirectoryPath { presentCompilation(in: target) }
		else { sheet = .export(target) }
	}

	func presentCompilation(in folder: URL) {
		guard sheet == nil, !working, !disconnected else { return }
		perform { sheet = .compilation(try compilationSelection(in: folder)) }
	}

	func compilationSelection(in folder: URL) throws -> CompilationSelection {
		let folders = directories
		guard let scope = folders.first(where: { $0.path == folder.path }) else {
			throw LibraryError.invalidLocation
		}
		// Use the complete sibling index regardless of search and disclosure.
		func selection(in directory: URL) -> CompilationSelection {
			let urls = metadata.manuallyOrdered(childrenByPath[directory.path] ?? [], in: directory)
			return CompilationSelection(directory: directory, items: urls.map { url in
				CompilationItem(id: url, isIncluded: metadata.details(for: url).included,
					children: url.hasDirectoryPath ? selection(in: url) : nil)
			})
		}
		return selection(in: scope)
	}

	var directory: URL {
		if case let .folder(url) = location { return url }
		return root
	}

	private var sortFolder: URL? { location == .all ? nil : directory }
	var sort: DocumentSort {
		get { metadata.sort(for: sortFolder) }
		set { metadata.setSort(newValue, for: sortFolder) }
	}

	// Keep only ten references, independent of pins, user sorting and last-opened dates.
	@ObservationIgnored private var recentCache: [URL]?
	private var recentDocuments: [URL] {
		if let recentCache { return recentCache }
		var newest: [(url: URL, modified: Date)] = []
		for url in documents {
			guard let date = fileDetails[url]?.modified else { continue }
			if newest.count == 10, let last = newest.last, date < last.modified { continue }
			let index = newest.firstIndex {
				date > $0.modified || (date == $0.modified && url.path < $0.url.path)
			} ?? newest.count
			if index < 10 {
				newest.insert((url, date), at: index)
				if newest.count > 10 { newest.removeLast() }
			}
		}
		let files = newest.map(\.url)
		recentCache = files
		return files
	}

	private var scopedItems: [URL] {
		if location == .recents { return recentDocuments }
		if location == .all { return documents }
		if location == .deleted { return [] }
		return childrenByPath[directory.path] ?? []
	}

	func disclosureState(for url: URL) -> Bool? {
		guard !showsColumns, url.hasDirectoryPath, query.isEmpty, hasChildren(url) else { return nil }
		return listExpansion.contains(url)
	}

	func hasChildren(_ folder: URL) -> Bool {
		childrenByPath[folder.path]?.isEmpty == false
	}

	func children(in folder: URL) -> [URL] {
		let items = childrenByPath[folder.path] ?? []
		return metadata.sort(for: folder).sorted(items.compactMap { fileDetails[$0] }, metadata: metadata)
	}

	func siblings(of url: URL) -> [URL] {
		let parent = url.deletingLastPathComponent()
		if location == .all || location == .recents || parent.path == directory.path { return visible }
		return children(in: parent)
	}

	var visible: [URL] {
		let revision = listRevision
		let order = metadata.orderRevision
		let sorting = location == .recents ? DocumentSort() : sort
		let opened = sorting.field == .lastOpened ? metadata.openedRevision : 0
		let filtering = !query.isEmpty
		if let prepared, prepared.revision == revision, prepared.metadata == order,
			prepared.opened == opened, prepared.sort == sorting, prepared.filtering == filtering { return prepared.files }
		let scope = scopedItems
		let filtered = filtering ? scope.filter(searchResults.contains) : scope
		let files = location == .recents ? filtered : sorting.sorted(filtered.compactMap { fileDetails[$0] }, metadata: metadata)
		prepared = (revision, order, opened, sorting, filtering, files)
		return files
	}

	func count(showing shown: Int) -> DocumentCount {
		guard case .folder = location else {
			return DocumentCount(shown: shown, total: scopedItems.count, filtering: !query.isEmpty, folders: 0)
		}
		var folders = folderCounts[directory.path, default: 0]
		var disclosed = 0
		if query.isEmpty && !showsColumns {
			for folder in listExpansion where matches(folder) {
				disclosed += childrenByPath[folder.path]?.count ?? 0
				folders += folderCounts[folder.path, default: 0]
			}
		}
		return DocumentCount(shown: shown + disclosed, total: scopedItems.count + disclosed,
							filtering: !query.isEmpty, folders: folders)
	}

	func matches(_ url: URL) -> Bool {
		if location == .deleted { return false }
		if location == .recents {
			guard recentDocuments.contains(url) else { return false }
		} else if location == .all {
			guard !url.hasDirectoryPath else { return false }
		} else {
			var parent = url.deletingLastPathComponent()
			guard parent.pathComponents.starts(with: directory.pathComponents) else { return false }
			while parent.path != directory.path {
				guard !showsColumns, query.isEmpty, listExpansion.contains(parent) else { return false }
				parent.deleteLastPathComponent()
			}
		}
		return query.isEmpty || searchResults.contains(url) || (searching && url.libraryTitle.localizedStandardContains(query))
	}

	let documentDrag = DocumentDrag()
	@ObservationIgnored weak var libraryUndoManager: UndoManager? {
		willSet {
			if libraryUndoManager !== newValue { libraryUndoManager?.removeAllActions(withTarget: self) }
		}
	}
	@ObservationIgnored var completedAnnouncement: ((String) -> Void)?
	@ObservationIgnored private var resultAfterDismissal: String?
	func reportLibraryResult(_ message: String, afterSheet: Bool = false) {
		if afterSheet && completedAnnouncement != nil {
			resultAfterDismissal = message
		} else {
			(completedAnnouncement ?? announceMovement)(message)
		}
	}

	@ObservationIgnored var announceMovement: (String) -> Void = { _ in }

	func document(for url: URL) -> Document {
		fileDetails[url] ?? Document(url: url)
	}

	// Keep the window's edited-state callback and refresh only the saved file.
	private func observeLibrarySaves(_ session: EditorSession) {
		session.canSaveLibraryFile = { [weak self] url in
			guard let self, let cloud = cloudStorage, cloud.contains(url), let cloudIdentity else { return true }
			guard let current = cloudAccess.identity() else { return false }
			return cloudIdentity.isEqual(current)
		}
		let updateWindow = session.editedStateChanged
		session.editedStateChanged = { [weak self, weak session] edited in
			updateWindow?(edited)
			if !edited, let file = session?.libraryURL { self?.refreshFile(file) }
		}
	}

	func refreshOpenDocuments() {
		for (_, url) in editorSessions.library { refreshFile(url) }
	}

	private func refreshFile(_ file: URL) {
		guard fileDetails[file] != nil else { return }
		// A fresh URL avoids reusing resource values cached during enumeration.
		let current = Document.readMetadata(URL(fileURLWithPath: file.path), cloud: cloudDetails[file])
		if current != fileDetails[file] {
			if current.modified != fileDetails[file]?.modified || current.created != fileDetails[file]?.created {
				recentCache = nil
				listRevision &+= 1
			}
			fileDetails[file] = current
			if location == .recents { setSelection(selection.intersection(recentDocuments)) }
			if !query.isEmpty { updateSearch() }
		}
	}

	convenience init() { self.init(storage: .local, welcomeBundle: .main) }

	init(storage: DocumentStorage, defaults: UserDefaults = .standard, welcomeBundle: Bundle? = nil,
		cloudAccess: CloudLibraryAccess? = nil) {
		self.cloudAccess = cloudAccess ?? CloudLibraryAccess()
		cloudEnabled = defaults.bool(forKey: "useICloudLibrary")
		presentationStyles = PresentationStyleStore(defaults: defaults)
		editorSessions = EditorSessionManager(defaults: defaults)
		local = storage
		self.defaults = defaults
		self.storage = storage
		location = .folder(storage.root)
		presentation = defaults.string(forKey: "libraryPresentation").flatMap(LibraryPresentation.init(rawValue:)) ?? .list
		metadata = DocumentLibraryMetadataStore(root: storage.root, defaults: defaults)
		positions = EditorPositionStore(defaults: defaults)
		positions.useLibraryRoot(storage.root)
		perform {
			// Only a new Library gets a sample. An empty existing Library may be intentional.
			let isNew = !FileManager.default.fileExists(atPath: storage.root.path)
			try storage.prepare()
			if isNew, let welcomeBundle, !defaults.bool(forKey: "useICloudLibrary") {
				do { try WelcomeDocument.install(in: storage, from: welcomeBundle) }
				catch { failure = String(localized: "Could not add the Welcome document. Choose Open Welcome Document in the Help menu to open a copy.") }
			}
			try reload()
			if let last = metadata.lastDocument, let url = documents.first(where: { $0.path == last.path }) {
				select(url)
			}
		}
	}

	func reload() throws {
		try reload(connecting: false)
	}

	private func reload(connecting: Bool) throws {
		var urls: [URL] = []
		var tree = [LibraryFolder]()
		var trash = [URL]()
		for location in locations {
			do {
				tree += try location.scan(location.root, documents: &urls)
				trash += try location.items(in: location.trash)
			} catch {
				// A missing container can precede the account-change notification.
				// Discard the partial scan and rebuild from the local Library only.
				guard !connecting, location.root == cloudStorage?.root,
					!FileManager.default.fileExists(atPath: location.root.path) else { throw error }
				if cloudIdentity != nil { cloudUnavailable() }
				else { detachCloud() }
				return
			}
		}
		let cloudTrash = (cloudStorage ?? storage).trash
		for url in remoteOnly {
			if url.deletingLastPathComponent().path == cloudTrash.path {
				if !trash.contains(url) { trash.append(url) }
			} else if !url.pathComponents.starts(with: cloudTrash.pathComponents), !urls.contains(url) {
				urls.append(url)
			}
		}
		var details: [URL: Document] = [:]
		for url in urls {
			if remoteOnly.contains(url), let cloud = cloudDetails[url] {
				details[url] = cloud
			} else {
				details[url] = Document.readMetadata(url, cloud: cloudDetails[url])
			}
		}
		let branches = tree.flatMap(\.flattened)
		for folder in branches { details[folder] = Document.readMetadata(folder) }
		// Reuse the scan for browsing and compilation. Each branch has its
		// own sibling order, independent of which other rows are disclosed.
		let grouped = Dictionary(grouping: urls + branches) { $0.deletingLastPathComponent().path }
		childrenByPath = grouped.mapValues(Document.nameOrder)
		folderCounts = grouped.mapValues { $0.filter(\.hasDirectoryPath).count }
		let known = Set(branches)
		sidebarExpansion.formIntersection(known)
		listExpansion.formIntersection(known)
		fileDetails = details
		folders = tree
		documents = Document.nameOrder(urls)
		deleted = trash
		if let trashSelection, !trash.contains(trashSelection) { self.trashSelection = nil }
		selection = selection.filter { details[$0] != nil }
		if case .folder(let folder) = location, !directories.contains(folder) {
			location = .folder((try? library(for: folder).root) ?? root)
		}
		if location == .recents { setSelection(selection.intersection(recentDocuments)) }
		if !query.isEmpty { updateSearch() }
	}

	private func perform(from owner: EditorSession? = nil, _ action: () throws -> Void) {
		do { try action() }
		catch {
			let message = error is LibraryError ? error.localizedDescription :
				String(localized: "The Library operation failed. \(error.localizedDescription) Check the file and its permissions.")
			if let owner { owner.failure = message } else { failure = message }
		}
	}

	func containsLibraryFile(_ url: URL) -> Bool {
		locations.contains { url.pathComponents.starts(with: $0.root.resolvingSymlinksInPath().pathComponents) }
	}

	func session(for url: URL) -> EditorSession? {
		guard let session = editorSessions.existing(at: url), session.libraryURL != nil else { return nil }
		return session
	}

	@discardableResult
	func open(_ url: URL, in mode: DocumentOpeningPreference? = nil,
				from owner: EditorSession? = nil) -> EditorSession? {
		guard !working, !disconnected else { return nil }
		if let existing = session(for: url) {
			metadata.recordOpened(url)
			presentEditor?(existing, mode)
			return existing
		}
		let path = url.standardizedFileURL.path
		guard let document = documents.first(where: { $0.path == path }) else {
			return nil
		}
		do {
			if remoteOnly.contains(document) {
				try FileManager.default.startDownloadingUbiquitousItem(at: document)
				throw DocumentAvailability.downloading(document.lastPathComponent)
			}
			let session = try editorSessions.openLibrary(document, positions: positions, metadata: metadata)
			metadata.recordOpened(document)
			presentEditor?(session, mode)
			observeLibrarySaves(session)
			return session
		} catch {
			let message = error is DocumentAvailability ? error.localizedDescription : String(localized: "Could not open \(url.libraryTitle). \(error.localizedDescription) Check the file's permissions and UTF-8 encoding.")
			if let owner { owner.failure = message } else { failure = message }
			return nil
		}
	}

	func sheetDismissed(from owner: EditorSession? = nil) {
		let url: URL?
		if let owner {
			url = owner.pendingOpen
			owner.pendingOpen = nil
		} else {
			url = pendingOpen
			pendingOpen = nil
			if let result = resultAfterDismissal {
				resultAfterDismissal = nil
				reportLibraryResult(result)
			}
		}
		if let url { open(url, from: owner) }
	}

	func finish(_ session: EditorSession) {
		if let url = session.libraryURL { refreshFile(url) }
		editorSessions.finish(session)
	}

	func saveLibraryEditors() -> Bool {
		save(sessions)
	}

	func saveAll() -> Bool {
		save(editorSessions.all)
	}

	private func save(_ documents: [EditorSession]) -> Bool {
		guard let failure = editorSessions.firstSaveFailure(in: documents) else { return true }
		presentEditor?(failure, nil)
		return false
	}

	// Only flush documents affected by this particular file operation.
	func flush(_ url: URL) -> Bool {
		let url = url.standardizedFileURL
		for (session, file) in editorSessions.library where file.pathComponents.starts(with: url.pathComponents) {
			if !session.save() {
				presentEditor?(session, nil)
				return false
			}
		}
		return true
	}

	func saveCopy(_ session: EditorSession) {
		let buffer = session.buffer
		guard let source = session.libraryURL, !session.closed, buffer.dirty else { return }
		perform(from: session) {
			let destination = session.cloudDisconnected ? local : try library(for: source)
			let copy = try destination.destination(session.title + " copy", in: destination.root,
													folder: false, unique: true, preserving: source)
			let incomplete = try session.recoverCopy(to: copy)
			let warning = String(localized: "Some images could not be copied to \(copy.lastPathComponent). Check the image links in the copy.")
			if session.cloudDisconnected {
				metadata.setLanguage(session.details.language, for: copy)
				metadata.setStyle(session.details.style, for: copy)
				let localPositions = EditorPositionStore(defaults: defaults)
				localPositions.useLibraryRoot(local.root)
				localPositions.save(position: buffer.position, for: copy)
				finish(session)
				dismissEditor?(session)
				try reload()
				if incomplete { failure = warning }
				return
			}
			session.save()
			updateTitle?(session)
			session.failure = incomplete ? warning : nil
			session.sheet = nil
			try reload()
		}
	}

	func select(_ url: URL?) {
		let item = url?.standardizedFileURL
		if let item, fileDetails[item] == nil || !matches(item) { return }
		setSelection(item.map { [$0] } ?? [])
	}

	func setSelection(_ items: Set<URL>) {
		let valid = items.filter { fileDetails[$0] != nil && matches($0) }
		guard valid != selection else { return }
		selection = valid
		if let selectedDocument { metadata.lastDocument = selectedDocument }
		else if valid.isEmpty { metadata.lastDocument = nil }
	}

	// Preserve the order of the rows, including disclosed branches. Moving a
	// selected folder already moves its descendants.
	func orderedItems(_ items: Set<URL>, includeDescendants: Bool = false) -> [URL] {
		guard items.count > 1 else { return Array(items) }
		var result = [URL]()
		func appendRows(_ rows: [URL]) {
			for url in rows {
				let chosen = items.contains(url)
				if chosen { result.append(url) }
				if url.hasDirectoryPath, listExpansion.contains(url), query.isEmpty, !chosen || includeDescendants {
					appendRows(children(in: url))
				}
			}
		}
		appendRows(visible)
		return result
	}

	func items(for url: URL) -> [URL] {
		selection.contains(url) ? orderedItems(selection) : [url]
	}

	// VoiceOver can focus a different row without changing the selection.
	func displaysRow(_ row: URL) -> Bool {
		guard containsItem(row) else { return false }
		let parent = row.deletingLastPathComponent()
		return showsColumns && parent != directory ? displayedColumns.contains(parent) : matches(row)
	}

	func openTargets(focusedRow: URL?) -> Set<URL> {
		guard sheet == nil, !working, !disconnected, location != .deleted else { return [] }
		if let row = focusedRow, displaysRow(row), row.hasDirectoryPath || !selection.contains(row) {
			return [row]
		}
		if let selected { return matches(selected) ? [selected] : [] }
		return selection.filter { !$0.hasDirectoryPath && matches($0) }
	}

	func openItems(_ urls: [URL]) {
		if urls.count == 1, let url = urls.first { activateItem(url) }
		else { for url in urls where !url.hasDirectoryPath { open(url) } }
	}

	func containsItem(_ url: URL) -> Bool {
		fileDetails[url] != nil
	}

	func sidebarLocation(showing items: Set<LibrarySidebarItem>) -> Location? {
		switch location {
		case .recents where !items.contains(.recents),
			.all where !items.contains(.allDocuments),
			.folder where !isRoot(directory) && !items.contains(.folders):
			return nil
		default: return location
		}
	}

	func setSidebarItem(_ item: LibrarySidebarItem, visible: Bool, settings: AppSettings) {
		let wasVisible = sidebarLocation(showing: settings.sidebarItems) != nil
		settings.setSidebarItem(item, visible: visible)
		if wasVisible && sidebarLocation(showing: settings.sidebarItems) == nil {
			navigate(.folder((try? library(for: directory).root) ?? root))
		}
	}

	func navigate(_ next: Location?) {
		guard var next else { return }
		if case .folder(let url) = next {
			let folder = url.standardizedFileURL
			guard isRoot(folder) || (folder.hasDirectoryPath && fileDetails[folder] != nil) else { return }
			next = .folder(folder)
			expandSidebar(to: folder)
		}
		guard location != next else { return }
		location = next
		search = ""
		if next == .deleted { select(nil) }
	}

	private func expandSidebar(to folder: URL) {
		guard let root = try? library(for: folder).root else { return }
		var parent = folder.deletingLastPathComponent()
		while parent.path != root.path && parent.pathComponents.starts(with: root.pathComponents) {
			sidebarExpansion.insert(parent)
			parent.deleteLastPathComponent()
		}
	}

	func activateItem(_ url: URL) {
		if url.hasDirectoryPath {
			navigate(.folder(url))
			select(nil)
		} else {
			open(url)
		}
	}

	@discardableResult
	func openParent() -> Bool {
		guard case .folder(let folder) = location, !isRoot(folder) else { return false }
		showInParent(folder)
		return true
	}

	private func showInParent(_ url: URL) {
		if !search.isEmpty { search = "" }
		navigate(.folder(url.deletingLastPathComponent()))
		if !isRoot(directory) { sidebarExpansion.insert(directory) }
		select(url)
	}

	private func reveal(_ url: URL) {
		search = ""
		if url.hasDirectoryPath {
			navigate(.folder(url))
			select(nil)
		} else {
			if location != .all { navigate(.folder(url.deletingLastPathComponent())) }
			select(url)
		}
	}

	func importDocuments(_ sources: [URL], into folder: URL, settings: AppSettings, includeImages: Bool,
						progress: (Int, URL) -> Void, review: DocumentImporter.Review) async throws -> DocumentImporter.Report {
		let folder = folder.standardizedFileURL
		guard !working, !disconnected, directories.contains(folder) else { throw DocumentAvailability.unavailable }
		working = true
		defer { working = false }
		let report = await DocumentImporter.run(sources, destination: folder, settings: settings,
			includeImages: includeImages, progress: progress, review: review,
			canWrite: { !self.disconnected && self.directories.contains(folder) })
		if !report.imported.isEmpty && !disconnected {
			do {
				try reload()
				reveal(folder)
				if let first = report.imported.first { select(first) }
			} catch {
				failure = String(localized: "The Library could not refresh after import. Reopen the Library to see the imported files.")
			}
		}
		return report
	}

	func saveToLibrary(_ session: EditorSession, name: String, parent: URL, assets: DocumentAssets.Plan? = nil) throws {
		let parent = parent.standardizedFileURL
		guard !working, !disconnected, directories.contains(parent),
				!session.closed, session.libraryURL == nil else { throw LibraryError.invalidLocation }
		let target = try library(for: parent).destination(name, in: parent, folder: false)
		guard editorSessions.existing(at: target) == nil else { throw LibraryError.exists }
		let text = session.buffer.currentText
		var plan: DocumentAssets.Plan
		if let assets {
			plan = assets
		} else if let source = session.externalURL {
			let options = AppSettings(defaults: defaults)
			let project = ProjectResourceResolver.Project(document: source, folders: options.projectFolders.folders,
				websiteRoot: options.websiteRoots.root(for: source))
			let collection = DocumentAssets.collect(DocumentAssets.localSources(text), project: project)
			guard collection.missing.isEmpty, collection.outside.isEmpty else { throw DocumentAssets.Failure.unsafe }
			plan = try DocumentAssets.Plan(text, images: collection.images)
		} else {
			plan = try DocumentAssets.Plan(text, images: [:])
		}
		guard plan.original.utf8.elementsEqual(text.utf8), session.markdownEditor?.hasMarkedText() != true else {
			throw DocumentAssets.Failure.changed
		}
		plan = plan.named(for: target)
		try plan.install(beside: target) { updated in
			try CoordinatedFileAccess.write(target) { try Data(updated.utf8).write(to: $0, options: .withoutOverwriting) }
		}
		session.applyImageReferences(plan)
		session.adoptFile(.library(target), text: plan.text, positions: positions, metadata: metadata)
		observeLibrarySaves(session)
		session.render.sourceChanged(session)
		updateTitle?(session)
		do { try reload() }
		catch { failure = String(localized: "Saved \(target.lastPathComponent), but the Library could not refresh. Reopen the Library.") }
	}

	func repairImages(_ plan: DocumentAssets.Plan, in file: URL) throws {
		let file = file.standardizedFileURL
		guard !working, !disconnected, documents.contains(file), !plan.edits.isEmpty else { throw LibraryError.invalidLocation }
		let owner = session(for: file)
		if let owner {
			guard !owner.closed, owner.markdownEditor?.hasMarkedText() != true,
				owner.buffer.currentText.utf8.elementsEqual(plan.original.utf8),
				owner.save() else { throw DocumentAssets.Failure.changed }
		}
		let plan = plan.named(for: file)
		try plan.install(beside: file) { updated in
			_ = try CoordinatedFileAccess.save(updated, replacing: Data(plan.original.utf8), at: file)
		}
		if let owner {
			owner.applyImageReferences(plan)
			owner.buffer.adoptFile(.library(file), text: plan.text)
			positions.save(position: owner.buffer.position, for: file)
			owner.render.sourceChanged(owner)
		}
		do { try reload() }
		catch { failure = String(localized: "Images saved. Reopen the Library to refresh the document list.") }
	}

	func create(_ name: String, parent: URL, folder: Bool, from owner: EditorSession? = nil) {
		guard !disconnected, !working else { return }
		perform(from: owner) {
			guard directories.contains(parent.standardizedFileURL) else { throw LibraryError.invalidLocation }
			let url = try library(for: parent).create(name, in: parent, folder: folder)
			try reload()
			if let owner {
				owner.pendingOpen = url
				owner.sheet = nil
			} else {
				// The Library sheet selects its result. Direct creation can still
				// enter the folder for subsequent programmatic document creation.
				if folder, case .folder = sheet {
					showInParent(url)
				} else {
					reveal(url)
					if !folder { pendingOpen = url }
				}
				sheet = nil
			}
		}
	}

	func duplicate(_ url: URL, from owner: EditorSession? = nil) {
		let url = url.standardizedFileURL
		guard !disconnected, !working else { return }
		guard containsItem(url), flush(url) else { return }
		perform(from: owner) {
			let target = try library(for: url).destination(url.libraryTitle + " copy", in: url.deletingLastPathComponent(),
												folder: url.hasDirectoryPath, unique: true, preserving: url)
			if url.hasDirectoryPath {
				try library(for: url).copyFolder(url, to: target)
			} else {
				try DocumentAssets.duplicate(url, to: target)
			}
			copyPreferences(url, to: target)
			try reload()
			if let owner { open(target, from: owner) } else {
				reveal(target)
				registerLibraryUndo(LibraryUndo(action: .duplicate, steps: [.init(target)]))
				reportLibraryResult(String(localized: "Duplicated \(url.lastPathComponent)."))
			}
		}
	}

	func copyPreferences(_ source: URL, to target: URL) {
		metadata.relocateTree(source, to: target, copying: true)
		positions.relocateTree(source, to: target, copying: true)
	}

	func relocateOnDisk(_ url: URL, parent: URL, name: String) throws -> URL {
		var updates: DocumentAssets.Plan?
		guard !isRoot(url), (try? library(for: url)) != nil, directories.contains(parent) else {
			throw LibraryError.invalidLocation
		}
		let target = try library(for: parent).relocate(url, to: parent, name: name) { updates = $0 }
		positions.relocateTree(url, to: target)
		metadata.relocateTree(url, to: target)
		for (session, file) in editorSessions.library where file.pathComponents.starts(with: url.pathComponents) {
			if let updates, file == url {
				session.applyImageReferences(updates)
				session.buffer.adoptFile(.library(target), text: updates.text)
				positions.save(position: session.buffer.position, for: target)
				session.render.sourceChanged(session)
			} else {
				session.buffer.location = .library(file.replacingAncestor(url, with: target))
				session.render.sourceChanged(session)
			}
			updateTitle?(session)
		}
		if case .folder(let folder) = location {
			location = .folder(folder.replacingAncestor(url, with: target))
		}
		return target
	}

	@discardableResult
	func relocate(_ url: URL, parent: URL, name: String, from owner: EditorSession? = nil, recordChange: Bool = true) -> URL? {
		let url = url.standardizedFileURL
		let parent = parent.standardizedFileURL
		guard !disconnected, !working, containsItem(url), flush(url) else { return nil }
		let fromSheet = sheet != nil
		var moved: URL?
		perform(from: owner) {
			let target = try relocateOnDisk(url, parent: parent, name: name)
			let next = selected?.replacingAncestor(url, with: target)
			if url.hasDirectoryPath {
				sidebarExpansion = Set(sidebarExpansion.map { $0.replacingAncestor(url, with: target) })
				listExpansion = Set(listExpansion.map { $0.replacingAncestor(url, with: target) })
			}
			if let owner { owner.sheet = nil } else { sheet = nil }
			try reload()
			if owner == nil, target.hasDirectoryPath, next == target {
				showInParent(target)
			} else if owner == nil, !target.hasDirectoryPath {
				reveal(target)
			} else {
				select(next.flatMap { matches($0) ? $0 : nil })
			}
			if recordChange && owner == nil {
				let rename = url.deletingLastPathComponent() == parent
				registerLibraryUndo(LibraryUndo(action: rename ? .rename : .move, steps: [.init(target, to: url)]))
				if rename { reportLibraryResult(String(localized: "Renamed to \(target.lastPathComponent)."), afterSheet: fromSheet) }
			}
			moved = target
		}
		return moved
	}

	func discardOnDisk(_ url: URL, to exact: URL? = nil, original: URL? = nil) throws -> URL {
		guard !isRoot(url) else { throw LibraryError.invalidLocation }
		let storage = try library(for: url)
		let target = try storage.discard(url, to: exact, original: original)
		for (session, file) in editorSessions.library where file.pathComponents.starts(with: url.pathComponents) {
			finish(session)
			dismissEditor?(session)
		}
		positions.relocateTree(url, to: target)
		metadata.relocateTree(url, to: target)
		selection = selection.filter { !$0.pathComponents.starts(with: url.pathComponents) }
		if directory.pathComponents.starts(with: url.pathComponents) { location = .folder(storage.root) }
		return target
	}

	func discard(_ url: URL) {
		transfer([url.standardizedFileURL], operation: .trash)
	}

	@discardableResult
	func restoreOnDisk(_ url: URL, to exact: URL? = nil) throws -> URL {
		let storage = try library(for: url)
		guard url.deletingLastPathComponent() == storage.trash else { throw LibraryError.invalidLocation }
		let target = try storage.restore(url, folders: directories.filter(storage.contains), to: exact)
		positions.relocateTree(url, to: target)
		metadata.relocateTree(url, to: target)
		return target
	}

	func restore(_ url: URL) {
		let url = url.standardizedFileURL
		guard !disconnected, !working else { return }
		guard deleted.contains(url) else { return }
		perform {
			let original = try library(for: url).originalLocation(of: url)
			let target = try restoreOnDisk(url)
			try reload()
			reveal(target)
			registerLibraryUndo(LibraryUndo(action: .restore, steps: [.init(target, to: url, original: original)]))
			reportLibraryResult(String(localized: "Restored \(target.lastPathComponent)."))
		}
	}

	func purge(_ url: URL) {
		let url = url.standardizedFileURL
		guard !disconnected, !working else { return }
		guard deleted.contains(url) else { return }
		perform {
			try library(for: url).purge(url)
			positions.relocateTree(url, to: nil)
			metadata.relocateTree(url, to: nil)
			try reload()
		}
	}
}

extension DocumentStore {
	func restorePreferredLibrary() async {
		guard !restored else { return }
		restored = true
		guard cloudEnabled else {
			await connectStyles()
			return
		}
		fallbackLocation = (location, selection, search)
		await enableCloud()
		if cloudStorage == nil {
			if defaults.object(forKey: "defaultCloudDocuments") as? Bool ?? true {
				stylesheets?.suspend()
				await presentationStyles.connect(to: local.root)
			} else { await connectStyles() }
		}
	}

	func enableCloud() async {
		guard !working, cloudStorage == nil else { return }
		guard !sessions.contains(where: { $0.cloudDisconnected }) else {
			storageStatus = String(localized: "Close the disconnected iCloud documents before reconnecting. Use Save a Copy for unsaved edits.")
			return
		}
		if !cloudEnabled {
			defaults.set(false, forKey: "defaultCloudDocuments")
			defaults.set(true, forKey: "useICloudLibrary")
			cloudEnabled = true
		}
		await verifyCloudConnection()
	}

	private func scheduleCloudCheck() {
		guard cloudEnabled, retry == nil else { return }
		let delay = retrySeconds
		retrySeconds = min(60, delay * 2)
		retry = Task { [weak self] in
			do { try await Task.sleep(for: .seconds(delay)) } catch { return }
			guard !Task.isCancelled, let self else { return }
			retry = nil
			await verifyCloudConnection()
		}
	}

	private func invalidateCloudCheck() {
		cloudRevision &+= 1
		retry?.cancel()
		retry = nil
	}

	// A notification can mean a sync setting changed, even for the same account.
	// Never reattach an existing editor using only the path of the container.
	func verifyCloudConnection() async {
		guard cloudEnabled else { return }
		invalidateCloudCheck()
		guard let token = cloudAccess.identity() else {
			cloudUnavailable(signedOut: true)
			return
		}
		if let cloudIdentity, !cloudIdentity.isEqual(token) {
			cloudUnavailable(changedAccount: true)
			return
		}
		guard !working else { scheduleCloudCheck(); return }
		cloudIdentity = token
		let revision = cloudRevision
		if cloudStorage == nil { storageStatus = String(localized: "Connecting to iCloud Drive…") }
		do {
			let url = try await cloudAccess.resolve()
			guard revision == cloudRevision, cloudEnabled else { return }
			guard validateCloudAccount() else { return }
			let cloud = DocumentStorage(root: url, cloud: true)
			if let connectedRoot {
				guard connectedRoot == cloud.root else {
					cloudUnavailable()
					return
				}
				// Never recreate a temporarily missing Library as an empty one.
				guard try cloud.root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
					else { throw DocumentAvailability.unavailable }
			}
			guard !working else { scheduleCloudCheck(); return }
			if cloudStorage == nil {
				let returning = connectedRoot != nil
				connectedRoot = cloud.root
				do {
					let startup = !returning && fallbackLocationUnchanged
					try await connectCloud(cloud, startup: startup, resuming: returning)
				} catch {
					if !returning { connectedRoot = nil }
					throw error
				}
				guard revision == cloudRevision, cloudEnabled, cloudStorage?.root == cloud.root else { return }
				guard validateCloudAccount() else { return }
			}
			if !monitoring { startMonitor() }
			if monitoring {
				retrySeconds = 1
				storageStatus = nil
			} else {
				storageStatus = String(localized: "Retrying iCloud Drive updates…")
				scheduleCloudCheck()
			}
		} catch {
			guard revision == cloudRevision, cloudEnabled else { return }
			// A failed lookup alone does not invalidate an accessible, verified Library.
			guard validateCloudAccount() else { return }
			if let active = cloudStorage,
				(try? active.root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
				if !monitoring { startMonitor() }
				storageStatus = String(localized: "Retrying iCloud Drive updates…")
				scheduleCloudCheck()
			} else {
				cloudUnavailable()
			}
		}
	}

	private var fallbackLocationUnchanged: Bool {
		guard let fallbackLocation else { return false }
		return location == fallbackLocation.location && selection == fallbackLocation.selection &&
			search == fallbackLocation.search
	}

	func connectCloud(_ cloud: DocumentStorage, startup: Bool = false) async throws {
		try await connectCloud(cloud, startup: startup, resuming: false)
	}

	private func connectCloud(_ cloud: DocumentStorage, startup: Bool, resuming: Bool) async throws {
		guard cloudStorage == nil, cloud.cloud, !local.contains(cloud.root), !cloud.contains(local.root) else {
			throw LibraryError.invalidLocation
		}
		guard !sessions.contains(where: { $0.cloudDisconnected && (!resuming || $0.libraryURL.map(cloud.contains) != true) })
			else { throw DocumentAvailability.busy }
		try cloud.prepare()
		cloudStorage = cloud
		do { try reload(connecting: true) }
		catch {
			cloudStorage = nil
			throw error
		}
		metadata.attachCloud(cloud.root)
		positions.attachCloud(cloud.root)
		storageStatus = nil
		// Earlier releases had only one preference. Preserve that location at launch.
		let preferred = defaults.object(forKey: "defaultCloudDocuments") as? Bool
			?? defaults.bool(forKey: "useICloudLibrary")
		defaults.set(true, forKey: "useICloudLibrary")
		cloudEnabled = true
		defaults.set(preferred, forKey: "defaultCloudDocuments")
		if preferred {
			storage = cloud
			if startup {
				navigate(.folder(root))
				if let path = defaults.string(forKey: "lastCloudDocument") {
					select(root.appendingPathComponent(path))
				}
			}
		}
		if resuming {
			for editor in cloudSessions where editor.cloudDisconnected {
				editor.resumeCloud(positions: positions, metadata: metadata)
			}
			if let resumeLocation, fallbackLocationUnchanged {
				navigate(resumeLocation.location)
				search = resumeLocation.search
				setSelection(resumeLocation.selection)
			}
			resumeLocation = nil
		}
		fallbackLocation = nil
		if startup || preferred || (stylesheets != nil && stylesheets?.root == nil) { await connectStyles() }
	}

	private func reviewStorageChange() async throws {
		guard sheet == nil, stylesheets?.busy != true, !presentationStyles.writing, !presentationStyles.loading else {
			throw DocumentAvailability.busy
		}
		if let review = presentationStyles.beforeSwitch, !(await review()) { throw CancellationError() }
	}

	func setDefaultCloud(_ cloud: Bool) async {
		guard !working, let destination = cloud ? cloudStorage : local, storage.cloud != cloud else { return }
		working = true
		defer { working = false }
		do {
			try await reviewStorageChange()
			guard !cloud || cloudStorage?.root == destination.root else { throw DocumentAvailability.unavailable }
			storage = destination
			defaults.set(cloud, forKey: "defaultCloudDocuments")
			storageStatus = nil
			await connectStyles()
		} catch is CancellationError { return }
		catch { storageStatus = error.localizedDescription }
	}

	func disableCloud() async {
		guard !working, cloudEnabled else { return }
		if cloudStorage == nil {
			clearCloudPreference()
			await stylesheets?.connect(to: local)
			return
		}
		working = true
		defer { working = false }
		do {
			if storage.cloud { try await reviewStorageChange() }
			let editors = cloudSessions
			guard cloudStorage != nil, sheet == nil, !editors.contains(where: { $0.sheet != nil }) else {
				throw DocumentAvailability.busy
			}
			guard save(editors) else { throw DocumentAvailability.saveFailed }
			for session in editors {
				finish(session)
				dismissEditor?(session)
			}
			clearCloudPreference()
			detachCloud()
			await stylesheets?.connect(to: local)
		} catch is CancellationError { return }
		catch { storageStatus = error.localizedDescription }
	}

	private func clearCloudPreference() {
		invalidateCloudCheck()
		cloudEnabled = false
		defaults.set(false, forKey: "useICloudLibrary")
		defaults.set(false, forKey: "defaultCloudDocuments")
		cloudIdentity = nil
		connectedRoot = nil
		resumeLocation = nil
		fallbackLocation = nil
		retrySeconds = 1
		storageStatus = nil
	}

	private func cloudUnavailable(signedOut: Bool = false, changedAccount: Bool = false) {
		invalidateCloudCheck()
		if cloudStorage != nil {
			resumeLocation = (location, selection, search)
			detachCloud()
			fallbackLocation = (location, selection, search)
		}
		if changedAccount {
			storageStatus = String(localized: "The iCloud account changed. Sign back in to the previous account or turn iCloud Drive off and on here to use the new account.")
		} else if signedOut {
			storageStatus = String(localized: "Check that you’re signed in and iCloud Drive is on. ghostWriter will retry automatically.")
		} else {
			storageStatus = String(localized: "iCloud Drive is temporarily unavailable. Retrying…")
		}
		scheduleCloudCheck()
	}

	func detachCloud() {
		guard let cloudStorage else { return }
		monitor.stop()
		monitoring = false
		for session in cloudSessions { session.disconnectCloud() }
		if storage.cloud {
			storage = local
			presentationStyles.disconnect()
			stylesheets?.suspend()
			Task { [weak self] in
				guard let self, !storage.cloud else { return }
				await presentationStyles.connect(to: local.root)
			}
		}
		self.cloudStorage = nil
		cloudDetails = [:]
		remoteOnly = []
		needsCloudRescan = false
		positions.attachCloud(nil)
		metadata.attachCloud(nil)
		if let permanentDeletion, cloudStorage.contains(permanentDeletion) { self.permanentDeletion = nil }
		if let pendingOpen, cloudStorage.contains(pendingOpen) { self.pendingOpen = nil }
		if case .folder(let folder) = location, cloudStorage.contains(folder) { navigate(.folder(local.root)) }
		perform { try reload() }
	}

	// The explicit migration path is separate from enabling either location.
	func changeRoot(to destination: DocumentStorage, copy: Bool, startup: Bool = false) async throws {
		guard cloudStorage == nil, sheet == nil, !sessions.contains(where: { $0.sheet != nil }),
				!startup || sessions.isEmpty else { throw DocumentAvailability.busy }
		if copy && disconnected { throw DocumentAvailability.signedOut }
		if copy && !remoteOnly.isEmpty {
			for file in remoteOnly { try FileManager.default.startDownloadingUbiquitousItem(at: file) }
			throw DocumentAvailability.downloading(String(localized: "The Library"))
		}
		guard stylesheets?.busy != true, !presentationStyles.writing, !presentationStyles.loading else { throw DocumentAvailability.busy }
		if let review = presentationStyles.beforeSwitch, !(await review()) { throw CancellationError() }
		try destination.prepare()
		guard saveLibraryEditors() else { throw DocumentAvailability.saveFailed }
		let previous = storage
		let oldPositions = positions
		let oldMetadata = metadata
		let openEditors = sessions
		for session in openEditors {
			finish(session)
			dismissEditor?(session)
		}
		var transfer: DocumentMigration.Transfer?
		if copy {
			let request = DocumentMigration(source: root, destination: destination.root,
											folderName: storage.cloud ? "From iCloud Drive" : "From My Mac")
			transfer = try await Task.detached { try request.copy() }.value
		}
		let priorCloudDetails = cloudDetails
		cloudDetails = [:]
		let offline = remoteOnly
		remoteOnly = []
		storage = destination
		do { try reload() }
		catch {
			storage = previous
			cloudDetails = priorCloudDetails
			remoteOnly = offline
			throw error
		}
		libraryUndoManager?.removeAllActions(withTarget: self)
		monitor.stop()
		disconnected = false
		metadata = DocumentLibraryMetadataStore(root: root, defaults: defaults,
			lastKey: storage.cloud ? "lastCloudDocument" : "lastLocalDocument")
		positions = EditorPositionStore(defaults: defaults,
			storageKey: storage.cloud ? "cloudEditingPositions" : "documentEditingPositions")
		positions.useLibraryRoot(root)
		selection = []
		location = .folder(root)
		search = ""
		trashSelection = nil
		permanentDeletion = nil
		if let transfer {
			metadata.copyDetails(from: oldMetadata, paths: transfer.paths, into: transfer.folder)
			positions.copyPositions(from: oldPositions, paths: transfer.paths, into: transfer.folder)
			storageStatus = transfer.paths.isEmpty ? String(localized: "Copied PowerPoint styles.") :
				String(localized: "Copied \(transfer.paths.count) documents to \(transfer.folder.lastPathComponent).")
		}
		if let last = metadata.lastDocument, let url = documents.first(where: { $0.path == last.path }) {
			select(url)
		}
		await connectStyles()
	}

	func applyCloudSnapshot(_ items: [URL: Document], structureChanged: Bool) throws {
		let previous = cloudDetails
		let needsScan = needsCloudRescan || structureChanged || previous.count != items.count || items.contains { url, item in
			previous[url]?.remoteOnly != item.remoteOnly
		}
		cloudDetails = items
		if needsScan {
			let oldRemote = remoteOnly
			remoteOnly = Set(items.compactMap { $0.value.remoteOnly ? $0.key : nil })
			do {
				try reload()
				needsCloudRescan = false
			} catch {
				needsCloudRescan = true
				cloudDetails = previous
				remoteOnly = oldRemote
				throw error
			}
		} else {
			var changedContent = false
			for (url, item) in items {
				guard let old = previous[url], old != item, var current = fileDetails[url] else { continue }
				if old.modified != item.modified || old.byteCount != item.byteCount || old.created != item.created {
					current = item.remoteOnly ? item : Document.readMetadata(URL(fileURLWithPath: url.path), cloud: item)
					changedContent = true
				} else {
					current.sync = item.sync
				}
				if fileDetails[url] != current { fileDetails[url] = current }
			}
			if changedContent {
				recentCache = nil
				listRevision &+= 1
				if location == .recents { setSelection(selection.intersection(recentDocuments)) }
				if !query.isEmpty { updateSearch() }
			}
		}
		for (session, url) in editorSessions.library where (cloudStorage ?? storage).contains(url) && !remoteOnly.contains(url) {
			session.checkForExternalChanges()
		}
	}

	private func validateCloudAccount() -> Bool {
		guard let cloudIdentity else { return false }
		guard let current = cloudAccess.identity() else {
			cloudUnavailable(signedOut: true)
			return false
		}
		guard cloudIdentity.isEqual(current) else {
			cloudUnavailable(changedAccount: true)
			return false
		}
		return true
	}

	private func startMonitor() {
		guard let cloudStorage else { return }
		monitor.stop()
		monitor.onStylesheetChange = { [weak self] in
			Task { [weak self] in
				guard let self, storage.cloud, storage.root == cloudStorage.root, validateCloudAccount() else { return }
				await stylesheets?.refresh()
			}
		}
		monitor.onStyleChange = { [weak self] in
			Task { [weak self] in
				guard let self, storage.cloud, storage.root == cloudStorage.root, validateCloudAccount() else { return }
				await presentationStyles.refresh()
			}
		}
		monitor.onChange = { [weak self] items, structureChanged in
			guard let self, self.cloudStorage?.root == cloudStorage.root else { return }
			guard validateCloudAccount() else { return }
			perform { try self.applyCloudSnapshot(items, structureChanged: structureChanged) }
		}
		monitor.onIdentityChange = { [weak self] in
			guard let self, self.cloudStorage?.root == cloudStorage.root else { return }
			await verifyCloudConnection()
		}
		monitoring = monitor.start(at: cloudStorage.root, startQuery: cloudAccess.startQuery)
	}
}
