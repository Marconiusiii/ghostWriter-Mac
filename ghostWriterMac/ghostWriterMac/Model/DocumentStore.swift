import Foundation
import Observation

enum LibrarySheet: Identifiable {
    case document(URL), folder(URL), rename(URL), move(URL), export(URL)
    var id: String { String(describing: self) }
}

@MainActor @Observable final class DocumentStore {
    private(set) var storage: DocumentStorage
    private(set) var metadata: DocumentLibraryMetadataStore
    private var fileDetails: [URL: Document] = [:]
    private var cloudDetails: [URL: Document] = [:]
    private var positions: EditorPositionStore
    private let local: DocumentStorage
    private let defaults: UserDefaults
    private let monitor = ICloudDocumentMonitor()
    private var restored = false
    private(set) var working = false
    private(set) var disconnected = false
    private(set) var remoteOnly = Set<URL>()
    var storageStatus: String?
    private(set) var sessions: [EditorSession] = []
    @ObservationIgnored var presentEditor: ((EditorSession, DocumentOpeningPreference?) -> Void)?
    @ObservationIgnored var dismissEditor: ((EditorSession) -> Void)?
    @ObservationIgnored var updateTitle: ((EditorSession) -> Void)?
    private var pendingOpen: URL?
    private(set) var folders: [LibraryFolder] = []
    private(set) var documents: [URL] = []
    private(set) var deleted: [URL] = []
    private(set) var location: Location = .all
    var trashSelection: URL?
    var sheet: LibrarySheet?
    var permanentDeletion: URL?
    var failure: String?
    @ObservationIgnored private var searchIndex = DocumentSearchIndex()
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    private var searchResults = Set<URL>()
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
            if let selected, !matches(selected) { select(nil) }
            return
        }

        // Keep the last completed results in place until the latest search
        // finishes so the list doesn't drop a selection between keystrokes.
        let index = searchIndex
        let sources = scopedDocuments.map { url in
            let file = document(for: url)
            return DocumentSearchIndex.Source(url: url, modified: file.modified, size: file.byteCount,
                                              local: !remoteOnly.contains(url))
        }
        searchTask = Task { [weak self] in
            guard let (next, matches) = try? await index.search(term, in: sources),
                  !Task.isCancelled, let self else { return }
            searchIndex = next
            searchResults = matches
            searching = false
            if let selected, !matches.contains(selected) { select(nil) }
        }
    }

    func waitForSearch() async { await searchTask?.value }

    private(set) var selected: URL?
    var root: URL { storage.root }
    var directories: [URL] { [root] + folders.flatMap(\.flattened) }

    var directory: URL {
        if case let .folder(url) = location { return url }
        return root
    }

    private var sortFolder: URL? { location == .all ? nil : directory }
    var sort: DocumentSort {
        get { metadata.sort(for: sortFolder) }
        set { metadata.setSort(newValue, for: sortFolder) }
    }

    private var scopedDocuments: [URL] {
        if location == .all { return documents }
        if location == .deleted { return [] }
        let path = directory.path
        return documents.filter { $0.deletingLastPathComponent().path == path }
    }

    var visible: [URL] {
        let scope = scopedDocuments
        let filtered = query.isEmpty ? scope : scope.filter(searchResults.contains)
        return sort.sorted(filtered.compactMap { fileDetails[$0] }, metadata: metadata)
    }

    func count(showing shown: Int) -> DocumentCount {
        DocumentCount(shown: shown, total: scopedDocuments.count, filtering: !query.isEmpty)
    }

    private func matches(_ url: URL) -> Bool {
        guard location == .all || (location != .deleted && url.deletingLastPathComponent().path == directory.path)
        else { return false }
        return query.isEmpty || searchResults.contains(url) || (searching && url.libraryTitle.localizedStandardContains(query))
    }

    func moveManually(_ file: URL, by delta: Int) {
        guard sort.field == .manual, query.isEmpty, delta == 1 || delta == -1 else { return }
        var files = visible
        guard let index = files.firstIndex(of: file), files.indices.contains(index + delta),
              metadata.details(for: file).pinned == metadata.details(for: files[index + delta]).pinned else { return }
        files.swapAt(index, index + delta)
        sort.manualOrder = files.map(metadata.key)
    }

    func document(for url: URL) -> Document {
        fileDetails[url] ?? Document(url: url)
    }

    func refreshOpenDocuments() {
        for session in sessions { refreshFile(session.url) }
    }

    private func refreshFile(_ file: URL) {
        guard fileDetails[file] != nil else { return }
        // A fresh URL avoids reusing resource values cached during enumeration.
        let current = Document.readMetadata(URL(fileURLWithPath: file.path), cloud: cloudDetails[file])
        if current != fileDetails[file] {
            fileDetails[file] = current
            if !query.isEmpty { updateSearch() }
        }
    }

    convenience init() { self.init(storage: .local) }

    init(storage: DocumentStorage, defaults: UserDefaults = .standard) {
        local = storage
        self.defaults = defaults
        self.storage = storage
        metadata = DocumentLibraryMetadataStore(root: storage.root, defaults: defaults)
        positions = EditorPositionStore(defaults: defaults)
        positions.useLibraryRoot(storage.root)
        perform {
            try storage.prepare()
            try reload()
            if let last = metadata.lastDocument, let url = documents.first(where: { $0.path == last.path }) {
                select(url)
            }
        }
    }

    private func reload() throws {
        var urls: [URL] = []
        let tree = try storage.scan(root, documents: &urls)
        var trash = try storage.items(in: storage.trash)
        for url in remoteOnly {
            if url.deletingLastPathComponent().path == storage.trash.path {
                if !trash.contains(url) { trash.append(url) }
            } else if !url.pathComponents.starts(with: storage.trash.pathComponents), !urls.contains(url) {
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
        fileDetails = details
        folders = tree
        documents = urls.sorted { $0.libraryTitle.localizedStandardCompare($1.libraryTitle) == .orderedAscending }
        deleted = trash
        if let trashSelection, !trash.contains(trashSelection) { self.trashSelection = nil }
        if storage.cloud, let selected, !urls.contains(selected) { select(nil) }
        if case .folder(let folder) = location, !directories.contains(folder) { location = .all }
        if !query.isEmpty { updateSearch() }
    }

    private func perform(from owner: EditorSession? = nil, _ action: () throws -> Void) {
        do { try action() }
        catch {
            let message = error is LibraryError ? error.localizedDescription :
                "The Library operation failed. \(error.localizedDescription) Check the file and its permissions."
            if let owner { owner.failure = message } else { failure = message }
        }
    }

    func session(for url: URL) -> EditorSession? {
        sessions.first { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }
    }

    @discardableResult
    func open(_ url: URL, in mode: DocumentOpeningPreference? = nil,
              from owner: EditorSession? = nil) -> EditorSession? {
        guard !working, !disconnected else { return nil }
        if let existing = session(for: url) {
            metadata.recordOpened(existing.url)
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
            let session = try EditorSession(url: document, positions: positions)
            metadata.recordOpened(document)
            sessions.append(session)
            presentEditor?(session, mode)
            return session
        } catch {
            let message = error is DocumentAvailability ? error.localizedDescription : "Could not open \(url.libraryTitle). \(error.localizedDescription) Check the file's permissions and UTF-8 encoding."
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
        }
        if let url { open(url, in: owner?.pendingMode, from: owner) }
        owner?.pendingMode = nil
    }

    func finish(_ session: EditorSession) {
        refreshFile(session.url)
        session.finish()
        sessions.removeAll { $0 === session }
    }

    func saveAll() -> Bool {
        var firstFailure: EditorSession?
        for session in sessions where !session.save() {
            if firstFailure == nil { firstFailure = session }
        }
        if let firstFailure { presentEditor?(firstFailure, nil) }
        return firstFailure == nil
    }

    // Only flush documents affected by this particular file operation.
    func flush(_ url: URL) -> Bool {
        for session in sessions where session.url.pathComponents.starts(with: url.pathComponents) {
            if !session.save() {
                presentEditor?(session, nil)
                return false
            }
        }
        return true
    }

    func saveCopy(_ session: EditorSession) {
        let buffer = session.buffer
        guard !session.closed, buffer.dirty else { return }
        perform(from: session) {
            if session.cloudDisconnected {
                let url = try local.destination(session.url.libraryTitle + " copy", in: local.root,
                                                folder: false, unique: true)
                try buffer.writeCopy(to: url)
                let localPositions = EditorPositionStore(defaults: defaults)
                localPositions.useLibraryRoot(local.root)
                localPositions.save(position: buffer.position, for: url)
                finish(session)
                dismissEditor?(session)
                return
            }
            let copy = try storage.destination(session.url.libraryTitle + " copy", in: root,
                                               folder: false, unique: true)
            try buffer.writeCopy(to: copy)
            session.save()
            updateTitle?(session)
            session.failure = nil
            session.sheet = nil
            try reload()
        }
    }

    func select(_ url: URL?) {
        guard url != selected, url.map({ fileDetails[$0] != nil && matches($0) }) ?? true else { return }
        selected = url
        metadata.lastDocument = url
    }

    func navigate(_ next: Location?) {
        guard let next, location != next else { return }
        location = next
        search = ""
        if next == .deleted { select(nil) }
    }

    private func reveal(_ url: URL) {
        search = ""
        if url.hasDirectoryPath {
            location = .folder(url)
            select(nil)
        } else {
            if location != .all { location = .folder(url.deletingLastPathComponent()) }
            select(url)
        }
    }

    func create(_ name: String, parent: URL, folder: Bool, from owner: EditorSession? = nil) {
        guard !disconnected, !working else { return }
        perform(from: owner) {
            let url = try storage.create(name, in: parent, folder: folder)
            try reload()
            if let owner {
                if case .newTab = owner.sheet { owner.pendingMode = .tabs }
                owner.pendingOpen = url
                owner.sheet = nil
            } else {
                reveal(url)
                if !folder { pendingOpen = url }
                sheet = nil
            }
        }
    }

    func duplicate(_ url: URL, from owner: EditorSession? = nil) {
        guard !disconnected, !working else { return }
        guard flush(url) else { return }
        perform(from: owner) {
            let target = try storage.destination(url.libraryTitle + " copy", in: url.deletingLastPathComponent(),
                                                 folder: url.hasDirectoryPath, unique: true)
            if url.hasDirectoryPath {
                try FileManager.default.copyItem(at: url, to: target)
            } else {
                let contents = try CoordinatedFileAccess.read(url)
                try CoordinatedFileAccess.write(target) { try contents.write(to: $0, options: .withoutOverwriting) }
            }
            metadata.relocateTree(url, to: target, copying: true)
            try reload()
            if let owner { open(target, from: owner) } else { reveal(target) }
        }
    }

    func relocate(_ url: URL, parent: URL, name: String, from owner: EditorSession? = nil) {
        guard !disconnected, !working else { return }
        guard flush(url) else { return }
        perform(from: owner) {
            let target = try storage.relocate(url, to: parent, name: name)
            positions.relocateTree(url, to: target)
            metadata.relocateTree(url, to: target)
            for session in sessions where session.url.pathComponents.starts(with: url.pathComponents) {
                session.buffer.url = session.url.replacingAncestor(url, with: target)
                updateTitle?(session)
            }
            if case .folder(let folder) = location {
                location = .folder(folder.replacingAncestor(url, with: target))
            }
            let next = selected?.replacingAncestor(url, with: target)
            if let owner { owner.sheet = nil } else { sheet = nil }
            try reload()
            if owner == nil, !target.hasDirectoryPath {
                reveal(target)
            } else {
                select(next.flatMap { visible.contains($0) ? $0 : nil })
            }
        }
    }

    func discard(_ url: URL) {
        guard !disconnected, !working else { return }
        guard flush(url) else { return }
        perform {
            let target = try storage.discard(url)
            for session in sessions.filter({ $0.url.pathComponents.starts(with: url.pathComponents) }) {
                finish(session)
                dismissEditor?(session)
            }
            positions.relocateTree(url, to: target)
            metadata.relocateTree(url, to: target)
            if selected?.pathComponents.starts(with: url.pathComponents) == true { select(nil) }
            if directory.pathComponents.starts(with: url.pathComponents) { location = .all }
            try reload()
        }
    }

    func restore(_ url: URL) {
        guard !disconnected, !working else { return }
        guard deleted.contains(url) else { return }
        perform {
            let target = try storage.restore(url, folders: directories)
            positions.relocateTree(url, to: target)
            metadata.relocateTree(url, to: target)
            try reload()
            reveal(target)
        }
    }

    func purge(_ url: URL) {
        guard !disconnected, !working else { return }
        guard deleted.contains(url) else { return }
        perform {
            try storage.purge(url)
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
        guard defaults.bool(forKey: "useICloudLibrary") else { return }
        await switchLibrary(cloud: true, copy: false, startup: true)
        if !storage.cloud {
            failure = "Could not open the iCloud Library. \(storageStatus ?? "") Select iCloud Drive in Settings to reconnect. The active Library is On My Mac."
        }
    }

    func switchLibrary(cloud: Bool, copy: Bool, startup: Bool = false) async {
        guard !working, cloud != storage.cloud else { return }
        working = true
        storageStatus = nil
        defer { working = false }
        do {
            let destination: DocumentStorage
            if cloud {
                let url = try await Task.detached { try DocumentStorage.cloudRoot() }.value
                destination = DocumentStorage(root: url, cloud: true)
            } else {
                destination = local
            }
            try await changeRoot(to: destination, copy: copy, startup: startup)
            defaults.set(cloud, forKey: "useICloudLibrary")
            if cloud { startMonitor() }
        } catch {
            storageStatus = error.localizedDescription
        }
    }

    // Resolve the destination before ending any editing sessions. Only the
    // Settings confirmation can request a copy or close existing editors.
    func changeRoot(to destination: DocumentStorage, copy: Bool, startup: Bool = false) async throws {
        guard sheet == nil, !sessions.contains(where: { $0.sheet != nil }),
              !startup || sessions.isEmpty else { throw DocumentAvailability.busy }
        if copy && disconnected { throw DocumentAvailability.signedOut }
        if copy && !remoteOnly.isEmpty {
            for file in remoteOnly { try FileManager.default.startDownloadingUbiquitousItem(at: file) }
            throw DocumentAvailability.downloading("The Library")
        }
        try destination.prepare()
        guard saveAll() else { throw DocumentAvailability.saveFailed }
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
        monitor.stop()
        disconnected = false
        metadata = DocumentLibraryMetadataStore(root: root, defaults: defaults,
            lastKey: storage.cloud ? "lastCloudDocument" : "lastLocalDocument")
        positions = EditorPositionStore(defaults: defaults,
            storageKey: storage.cloud ? "cloudEditingPositions" : "documentEditingPositions")
        positions.useLibraryRoot(root)
        selected = nil
        location = .all
        search = ""
        trashSelection = nil
        permanentDeletion = nil
        if let transfer {
            metadata.copyDetails(from: oldMetadata, paths: transfer.paths, into: transfer.folder)
            positions.copyPositions(from: oldPositions, paths: transfer.paths, into: transfer.folder)
            storageStatus = "Copied \(transfer.paths.count) documents to \(transfer.folder.lastPathComponent)."
        }
        if let last = metadata.lastDocument, let url = documents.first(where: { $0.path == last.path }) {
            select(url)
        }
    }

    private func startMonitor() {
        monitor.onChange = { [weak self] items in
            guard let self, storage.cloud else { return }
            cloudDetails = items
            remoteOnly = Set(items.compactMap { $0.value.remoteOnly ? $0.key : nil })
            perform { try self.reload() }
            for session in sessions where !remoteOnly.contains(session.url) {
                session.checkForExternalChanges()
            }
        }
        monitor.onIdentityChange = { [weak self] in
            guard let self, storage.cloud else { return }
            monitor.stop()
            disconnected = true
            search = ""
            defaults.set(false, forKey: "useICloudLibrary")
            for session in sessions { session.cloudDisconnected = true }
            failure = "The iCloud Library is unavailable. Switch to On My Mac in Library Settings and check your Apple Account."
        }
        monitor.start(at: root)
    }
}
