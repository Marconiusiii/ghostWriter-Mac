import Foundation
import Observation

@MainActor @Observable final class PresentationStyleStore {
	typealias Entry = PresentationStyleFile
	private let defaults: UserDefaults
	private static let collection = BuiltInExportTheme.allCases.compactMap { theme -> Entry? in
		guard let style = try? theme.presentation() else { return nil }
		return Entry(id: theme.id, name: theme.name, style: style)
	}
	static let builtIns = PowerPointTheme.allCases.map { theme in
		var style = PresentationStyle()
		style.theme = theme
		return Entry(id: theme.rawValue, name: theme.label, style: style)
	} + collection
	private(set) var custom = [Entry]()
	private(set) var root: URL?
	private(set) var loading = false
	private(set) var writing = false
	private(set) var problem: String?
	private var preferred: String
	@ObservationIgnored private var revision = 0
	@ObservationIgnored private var pendingRefresh = false
	@ObservationIgnored var beforeSwitch: (() async -> Bool)?
	var entries: [Entry] { Self.builtIns + custom }
	var selectedID: String { selected.id }
	var selected: Entry { entries.first { $0.id == preferred } ?? Self.builtIns[0] }

	init(defaults: UserDefaults) {
		self.defaults = defaults
		preferred = defaults.string(forKey: "presentationTheme") ?? PowerPointTheme.warmPaper.rawValue
	}

	func disconnect() {
		revision += 1
		root = nil
		custom = []
		loading = false
		problem = DocumentAvailability.signedOut.localizedDescription
	}

	func connect(to url: URL) async {
		if root != url {
			revision += 1
			loading = false
			custom = []
			root = url
		}
		await refresh()
	}

	private func checkPendingRefresh() {
		guard pendingRefresh else { return }
		pendingRefresh = false
		Task { await refresh() }
	}

	func refresh() async {
		guard let root else { return }
		guard !writing, !loading else {
			pendingRefresh = true
			return
		}
		loading = true
		revision += 1
		let token = revision
		defer {
			if token == revision {
				loading = false
				checkPendingRefresh()
			}
		}
		let legacy = defaults.data(forKey: "presentationStyles")
		do {
			let snapshot = try await Task.detached(priority: .userInitiated) {
				let storage = PresentationStyleStorage(root: root)
				if let legacy { try storage.merge(Entry.legacy(legacy)) }
				return try storage.load()
			}.value
			guard revision == token else { return }
			if legacy != nil && snapshot.problem == nil { defaults.removeObject(forKey: "presentationStyles") }
			custom = snapshot.entries.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
			problem = snapshot.problem
		} catch {
			if revision == token { problem = error.localizedDescription }
		}
	}

	func select(_ id: String) {
		guard entries.contains(where: { $0.id == id }) else { return }
		preferred = id
		defaults.set(id, forKey: "presentationTheme")
	}

	func validName(_ name: String, renaming id: String? = nil) -> Bool {
		let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
		return !trimmed.isEmpty && !entries.contains {
			$0.id != id && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame &&
				!(id != nil && $0.builtIn && custom.contains { $0.id == id && $0.name == trimmed })
		}
	}

	@discardableResult func save(_ style: PresentationStyle, name: String,
		replacing previous: Entry? = nil, newID: String? = nil) async throws -> Entry {
		guard let root, !loading, !writing else { throw PresentationStyleStorage.Failure.unavailable }
		guard validName(name, renaming: previous?.id) else { throw LibraryError.exists }
		if let previous, !custom.contains(previous) { throw PresentationStyleStorage.Failure.changed }
		let entry = Entry(id: previous?.id ?? newID ?? UUID().uuidString,
			name: name.trimmingCharacters(in: .whitespacesAndNewlines), style: style)
		writing = true
		defer {
			writing = false
			checkPendingRefresh()
		}
		try await Task.detached(priority: .userInitiated) {
			try PresentationStyleStorage(root: root).write(entry, replacing: previous)
		}.value
		guard root == self.root else { throw PresentationStyleStorage.Failure.unavailable }
		custom.removeAll { $0.id == entry.id }
		custom.append(entry)
		custom.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
		if previous == nil { select(entry.id) }
		return entry
	}

	func delete(_ entry: Entry) async throws {
		guard let root, !loading, !writing, custom.contains(entry) else { throw PresentationStyleStorage.Failure.unavailable }
		writing = true
		defer {
			writing = false
			checkPendingRefresh()
		}
		try await Task.detached(priority: .userInitiated) {
			try PresentationStyleStorage(root: root).delete(entry)
		}.value
		guard root == self.root else { return }
		custom.removeAll { $0.id == entry.id }
		if preferred == entry.id { select(entry.style.theme.rawValue) }
	}
}
