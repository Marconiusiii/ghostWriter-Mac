import Foundation
import Observation

enum DocumentStep: String, CaseIterable {
	case up = "Move Up"
	case down = "Move Down"
	case top = "Move to Top"
	case bottom = "Move to Bottom"
}

enum DocumentPlacement: Equatable {
	case above(URL), below(URL), top, bottom, folder(URL)

	func message(in store: DocumentStore) -> String {
		if case .folder(let folder) = self { return String(localized: "Moved into \(store.folderTitle(folder)).") }
		return message(root: store.root, library: store.storage.name)
	}

	func message(root: URL, library: String) -> String {
		switch self {
		case .above(let file): String(localized: "Moved above \(file.libraryTitle).")
		case .below(let file): String(localized: "Moved below \(file.libraryTitle).")
		case .top: String(localized: "Moved to Top.")
		case .bottom: String(localized: "Moved to Bottom.")
		case .folder(let folder): String(localized: "Moved into \(folder.path == root.path ? library : folder.lastPathComponent).")
		}
	}
}

// Positions are relative to the pinned or unpinned documents, never a mixture.
struct ManualOrder {
	let files: [URL]
	let group: [URL]
	let source: URL
	let current: Int?
	let others: [URL]
	let moving: [URL]
	var count: Int { others.count + 1 }

	init(_ files: [URL], source: URL, metadata: DocumentLibraryMetadataStore, selection: Set<URL> = []) {
		self.files = files
		self.source = source
		let pinned = metadata.details(for: source).pinned
		let members = selection.contains(source) ? selection : [source]
		let peers = files.filter { metadata.details(for: $0).pinned == pinned }
		moving = peers.filter(members.contains)
		group = peers.filter { !members.contains($0) || $0 == source }
		current = group.firstIndex(of: source)
		others = peers.filter { !members.contains($0) }
	}

	func placement(for step: DocumentStep) -> DocumentPlacement? {
		guard let current else { return nil }
		switch step {
		case .up: return current > 0 ? .above(group[current - 1]) : nil
		case .down: return current + 1 < count ? .below(group[current + 1]) : nil
		case .top: return current > 0 ? .top : nil
		case .bottom: return current + 1 < count ? .bottom : nil
		}
	}

	func placement(at offset: Int, from previous: Int? = nil, nameNeighbor: Bool = false) -> DocumentPlacement? {
		guard let origin = previous ?? current, offset != origin, (0..<count).contains(offset) else { return nil }
		if !nameNeighbor && offset == 0 { return .top }
		if !nameNeighbor && offset == count - 1 { return .bottom }
		return offset < origin ? .above(others[offset]) : .below(others[offset - 1])
	}

	func offset(for placement: DocumentPlacement) -> Int? {
		switch placement {
		case .top: 0
		case .bottom: others.count
		case .above(let url): others.firstIndex(of: url)
		case .below(let url): others.firstIndex(of: url).map { $0 + 1 }
		case .folder: nil
		}
	}

	func orderedFiles(inserting file: URL, at offset: Int) -> [URL] {
		var reordered = others
		reordered.insert(contentsOf: moving.count > 1 ? moving : [file], at: offset)
		let members = Set(group).union(moving)
		let remainder = files.filter { !members.contains($0) }
		// The sort keeps pin groups separate. Preserve the other group's order.
		return reordered + remainder
	}
}

extension DocumentStore {
	func canReorder(_ url: URL) -> Bool {
		guard location != .deleted, location != .recents, !working, !disconnected, query.isEmpty else { return false }
		let scope = location == .all ? nil : url.deletingLastPathComponent()
		return metadata.sort(for: scope).field == .manual
	}

	func currentOrder(for url: URL, selection: Set<URL> = []) -> ManualOrder? {
		let url = url.standardizedFileURL
		guard canReorder(url), selection.count < 2 ||
			selection.allSatisfy({ $0.deletingLastPathComponent() == url.deletingLastPathComponent() }) else { return nil }
		let order = ManualOrder(siblings(of: url), source: url, metadata: metadata, selection: selection)
		guard selection.isEmpty || order.moving.count == selection.count else { return nil }
		return order.current == nil ? nil : order
	}

	func order(for url: URL, destination: URL) -> ManualOrder? {
		let url = url.standardizedFileURL
		let destination = destination.standardizedFileURL
		guard !destination.pathComponents.starts(with: url.pathComponents) else { return nil }
		if url.deletingLastPathComponent().path == destination.path {
			return currentOrder(for: url)
		}
		let ordering = metadata.sort(for: destination)
		guard ordering.field == .manual else { return nil }
		return ManualOrder(children(in: destination),
							source: url, metadata: metadata)
	}

	@discardableResult
	func moveFromKeyboard(_ step: DocumentStep, focusedRow: URL?) -> Bool {
		guard sheet == nil, documentDrag.activeSource == nil else { return false }
		let items: [URL]
		if let row = focusedRow {
			guard displaysRow(row) else { return false }
			items = self.items(for: row)
		} else {
			guard !selection.isEmpty, selection.allSatisfy(displaysRow) else { return false }
			items = orderedItems(selection)
		}
		guard let source = items.first, let order = currentOrder(for: source, selection: Set(items)) else { return false }
		// At a boundary, keep the selection on the item being moved.
		if let placement = order.placement(for: step) { commit(order, placement: placement) }
		return true
	}

	func moveSelection(_ urls: [URL], step: DocumentStep) {
		guard let source = urls.first, let order = currentOrder(for: source, selection: Set(urls)),
			let placement = order.placement(for: step) else { return }
		commit(order, placement: placement)
	}

	func move(_ url: URL, step: DocumentStep) {
		guard let order = currentOrder(for: url), let placement = order.placement(for: step) else { return }
		commit(order, placement: placement)
	}

	@discardableResult
	func commit(_ order: ManualOrder, placement: DocumentPlacement, announced: Bool = false) -> Bool {
		guard canReorder(order.source), let current = order.current,
				let offset = order.offset(for: placement), current != offset else { return false }
		let scope = location == .all ? nil : order.source.deletingLastPathComponent()
		let previous = LibraryUndo.Order(scope, in: self)
		var ordering = metadata.sort(for: scope)
		ordering.manualOrder = order.orderedFiles(inserting: order.source, at: offset).map(metadata.key)
		metadata.setSort(ordering, for: scope)
		setSelection(Set(order.moving))
		let fromSheet = sheet != nil
		if case .move = sheet { sheet = nil }
		registerLibraryUndo(LibraryUndo(action: .move, order: previous, reordered: order.moving))
		if !announced { reportLibraryResult(placement.message(in: self), afterSheet: fromSheet) }
		return true
	}

	@discardableResult
	func moveItem(_ url: URL, into folder: URL, position: Int? = nil, announced: Bool = false) -> Bool {
		let url = url.standardizedFileURL
		let folder = folder.standardizedFileURL
		guard !working, !disconnected, directories.contains(folder),
				containsItem(url) else { return false }
		let order = order(for: url, destination: folder)
		if let position {
			guard let order, (1...order.count).contains(position) else { return false }
		}
		if url.deletingLastPathComponent().path == folder.path {
			guard let position, let order, let placement = order.placement(at: position - 1) else { return false }
			return commit(order, placement: placement)
		}
		let fromSheet = sheet != nil
		let previous = LibraryUndo.Order(folder, in: self)
		guard let target = relocate(url, parent: folder, name: url.libraryTitle, recordChange: false) else { return false }
		if let order {
			var ordering = metadata.sort(for: folder)
			ordering.manualOrder = order.orderedFiles(inserting: target, at: (position ?? order.count) - 1)
				.map(metadata.key)
			metadata.setSort(ordering, for: folder)
		}
		transferCompleted()
		registerLibraryUndo(LibraryUndo(action: .move, steps: [.init(target, to: url)], order: previous))
		if !announced {
			reportLibraryResult(DocumentPlacement.folder(folder).message(in: self), afterSheet: fromSheet)
		}
		return true
	}
}

enum MovementTarget: Equatable {
	case row(URL, below: Bool)
	case centered(URL)
	case folder(URL)
	case unavailable

	var url: URL? {
		switch self {
		case .row(let url, _), .centered(let url), .folder(let url): url
		case .unavailable: nil
		}
	}
}

@Observable final class DocumentDrag {
	private(set) var source: URL?
	private(set) var indicator: MovementTarget?
	private var last: DocumentPlacement?
	private var rejected = false
	private var initialOrder: ManualOrder?
	private weak var store: DocumentStore?
	private(set) var id: UUID?

	// A mouse hold can precede a system drag, or end without pointer travel.
	// Keep it separate so a click or ordinary row navigation never starts a move.
	private var held: URL?
	private var sources = [URL]()
	var activeSource: URL? { source ?? held }
	private var navigated: URL?
	private var voiceOverDrag = false

	func beginColumnDrag(_ first: URL, items: [URL], in store: DocumentStore) -> UUID {
		let token = begin(first, in: store)
		sources = items
		initialOrder = store.currentOrder(for: first, selection: Set(items))
		return token
	}

	func columnTarget(parent: URL, rows: [URL], row: Int, above: Bool) -> MovementTarget {
		if row == -1 { return .folder(parent) }
		if above {
			if row == rows.count, let last = rows.last { return .row(last, below: true) }
			return rows.indices.contains(row) ? .row(rows[row], below: false) : .unavailable
		}
		guard rows.indices.contains(row) else { return .unavailable }
		return cursorTarget(rows[row])
	}

	func hold(_ url: URL, in store: DocumentStore? = nil) {
		guard held == nil, source == nil else { return }
		held = url
		sources = store?.items(for: url) ?? [url]
	}

	// Make destinations available before the first cursor move, without
	// treating a mouse down by itself as a drag.
	func navigationOrder(in store: DocumentStore) -> ManualOrder? {
		guard let file = source ?? held, store.canReorder(file), store.sheet == nil else { return nil }
		return initialOrder ?? store.currentOrder(for: file, selection: Set(sources))
	}

	private func centeredPlacement(_ url: URL, in order: ManualOrder) -> DocumentPlacement? {
		guard let index = order.group.firstIndex(of: url) else { return nil }
		let previous = last.flatMap(order.offset(for:))
		if previous == index { return last }
		return order.placement(at: index, from: previous, nameNeighbor: true)
	}

	private func cursorTarget(_ url: URL) -> MovementTarget {
		url.hasDirectoryPath && url != activeSource ? .folder(url) : .centered(url)
	}

	private func accepts(_ folder: URL) -> Bool {
		!sources.isEmpty && !sources.contains { folder.pathComponents.starts(with: $0.pathComponents) } &&
			sources.contains { $0.deletingLastPathComponent().path != folder.path }
	}

	func movementLabel(for url: URL, order: ManualOrder?, in store: DocumentStore) -> String? {
		guard activeSource != nil else { return nil }
		if case .folder(let folder) = cursorTarget(url) {
			return accepts(folder) ? DocumentPlacement.folder(folder).message(in: store) : String(localized: "Can't move here.")
		}
		guard let order else { return url == activeSource ? nil : String(localized: "Can't move here.") }
		guard let placement = centeredPlacement(url, in: order) else {
			// The held document has no direction until the cursor moves.
			return url == order.source ? nil : String(localized: "Can't move here.")
		}
		return placement.message(in: store)
	}

	func navigate(to url: URL, in store: DocumentStore, spokenByRow: Bool = false) {
		guard let file = activeSource, store.sheet == nil else { return }
		if source == nil {
			guard file != url else { return }
			prepare(file, in: store)
		}
		navigated = url
		hover(cursorTarget(url), spokenByRow: spokenByRow)
	}

	func release(_ url: URL) {
		guard held == url else { return }
		held = nil
		// Once AppKit has a drag session its drop delegate owns completion.
		guard id == nil else { return }
		if let navigated { _ = drop(cursorTarget(navigated)) }
	}

	func endHold(_ url: URL) {
		guard held == url else { return }
		held = nil
		if id == nil { cancel() }
	}

	func begin(_ url: URL, in store: DocumentStore, voiceOver: Bool = false) -> UUID {
		let token = UUID()
		voiceOverDrag = voiceOver
		if source != url {
			prepare(url, in: store)
			store.announceMovement(String(localized: "Moving \(url.libraryTitle)."))
		}
		id = token
		return token
	}

	private func prepare(_ url: URL, in store: DocumentStore) {
		source = url
		self.store = store
		navigated = nil
		if held != url { sources = store.items(for: url) }
		initialOrder = store.currentOrder(for: url, selection: Set(sources))
		indicator = nil
		rejected = false
		last = nil
	}

	func rowTarget(_ url: URL, y: CGFloat, height: CGFloat) -> MovementTarget {
		// A row's center is the normal destination for cursor navigation.
		// Keep the explicit upper and lower accessibility drop points at 25/75%.
		if let navigated, url == source { return cursorTarget(navigated) }
		if height <= 0 || (height / 3 ... height * 2 / 3).contains(y) {
			return cursorTarget(url)
		}
		return .row(url, below: y > height / 2)
	}

	private func placement(_ target: MovementTarget) -> DocumentPlacement? {
		guard let source, let store, !store.working, !store.disconnected, store.sheet == nil else { return nil }
		switch target {
		case .centered(let url):
			guard store.canReorder(source), let order = initialOrder else { return nil }
			return centeredPlacement(url, in: order)
		case .row(let url, let below):
			guard store.canReorder(source), let order = initialOrder, let current = order.current else { return nil }
			// Compare with the last preview, not just the start. Reversing
			// direction must name the neighbor just crossed, even on the way back.
			let offset: Int
			if url == source {
				offset = current
			} else if let index = order.others.firstIndex(of: url) {
				offset = index + (below ? 1 : 0)
			} else {
				return nil
			}
			let previous = last.flatMap(order.offset(for:))
			if previous == offset { return last }
			return order.placement(at: offset, from: previous)
		case .folder(let folder):
			guard accepts(folder), store.directories.contains(folder) else { return nil }
			return .folder(folder)
		case .unavailable: return nil
		}
	}

	// Native drag callbacks can arrive before the cursor reaches the row.
	// Use the row's label for the whole drag, regardless of callback order.
	private func usesRowLabel(_ target: MovementTarget) -> Bool {
		guard voiceOverDrag else { return false }
		if case .folder(let url) = target { return navigated == url }
		switch target {
		case .row, .centered: return true
		case .folder, .unavailable: return false
		}
	}

	@discardableResult
	func hover(_ target: MovementTarget, spokenByRow: Bool = false) -> Bool {
		guard let store, let source else { return false }
		if indicator == target { return true }
		let shouldAnnounce = !spokenByRow && !usesRowLabel(target)
		guard let placement = placement(target) else {
			indicator = nil
			last = nil
			// Crossing the source or its original gap is not a failed move.
			let original = target.url == source || target.url.map { initialOrder?.others.contains($0) == true } == true
			if !original && !rejected && shouldAnnounce { store.announceMovement(String(localized: "Can't move here.")) }
			rejected = !original
			return false
		}
		let original = initialOrder.map { $0.offset(for: placement) == $0.current } ?? false
		if case .centered(let url) = target, let order = initialOrder,
			let index = order.group.firstIndex(of: url), let current = order.current {
			indicator = original ? nil : .row(url, below: index > current)
		} else {
			indicator = original ? nil : target
		}
		rejected = false
		if last != placement {
			last = placement
			if shouldAnnounce {
				store.announceMovement(placement.message(in: store))
			}
		}
		return !original
	}

	func exit(_ target: URL?) {
		if indicator?.url == target { indicator = nil }
	}

	func drop(_ target: MovementTarget) -> Bool {
		guard let store, let source, let placement = placement(target) else {
			cancel()
			return false
		}
		let initial = initialOrder
		let moving = sources
		let announced = placement == last || usesRowLabel(target)
		reset()
		if case .folder(let folder) = placement {
			return store.transfer(moving, operation: .move(folder), announced: announced)
		}
		guard let order = store.currentOrder(for: source, selection: Set(moving)),
			order.files == initial?.files, order.group == initial?.group else {
			store.announceMovement(String(localized: "Move canceled."))
			return false
		}
		guard store.commit(order, placement: placement, announced: announced) else {
			store.announceMovement(String(localized: "Move canceled."))
			return false
		}
		return true
	}

	func cancel() {
		let moving = source != nil
		reset()
		if moving { store?.announceMovement(String(localized: "Move canceled.")) }
	}

	private func reset() {
		id = nil
		voiceOverDrag = false
		held = nil
		navigated = nil
		source = nil
		sources = []
		indicator = nil
		initialOrder = nil
		last = nil
		rejected = false
	}
}
