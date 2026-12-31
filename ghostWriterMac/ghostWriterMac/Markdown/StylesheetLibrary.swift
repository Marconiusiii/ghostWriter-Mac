import Foundation
import Observation

@MainActor @Observable final class StylesheetLibrary {
	typealias File = CustomStylesheet
	typealias Failure = StylesheetStorage.Failure
	private let defaults: UserDefaults
	private var preference: String
	private(set) var files: [File]
	private(set) var root: URL?
	private(set) var cloud = false
	@ObservationIgnored var removed: ((UUID) -> Void)?
	private(set) var busy = false
	private(set) var problem: String?
	@ObservationIgnored private var registered = [UUID: StylesheetFilePresenter.Registration]()
	@ObservationIgnored private var revision = 0
	@ObservationIgnored private var suspended = false
	@ObservationIgnored private var refreshAgain = false
	@ObservationIgnored private var writeTask: Task<File, Error>?
	@ObservationIgnored private var refreshTask: Task<Void, Never>?
	@ObservationIgnored var available: () -> Bool = { true }

	init(defaults: UserDefaults) {
		self.defaults = defaults
		let preferred = defaults.bool(forKey: "useICloudLibrary") &&
			(defaults.object(forKey: "defaultCloudDocuments") as? Bool ?? true)
		let key = Self.preferenceKey(defaults, cloud: preferred)
		preference = key
		files = AppSettings.stylesheets(from: defaults.data(forKey: key))
	}

	private static func preferenceKey(_ defaults: UserDefaults, cloud: Bool) -> String {
		let original = defaults.object(forKey: "originalCSSLibrary") as? Bool ?? cloud
		return AppSettings.stylesheetKey + (original == cloud ? "" : ".other")
	}

	func suspend() {
		revision &+= 1
		writeTask?.cancel()
		writeTask = nil
		refreshTask?.cancel()
		refreshTask = nil
		refreshAgain = false
		busy = false
		suspended = true
		registered.removeAll()
	}

	func connect(to storage: DocumentStorage) async {
		let same = root == storage.root
		suspend()
		suspended = false
		root = storage.root
		cloud = storage.cloud
		problem = nil
		// Assign pre-Styler imports to the preferred Library once. Never publish
		// On My Mac imports to iCloud just because the default location changed.
		let origin = "originalCSSLibrary"
		if defaults.object(forKey: origin) == nil { defaults.set(storage.cloud, forKey: origin) }
		preference = Self.preferenceKey(defaults, cloud: storage.cloud)
		if !same { files = AppSettings.stylesheets(from: defaults.data(forKey: preference)) }
		await refresh()
	}

	private func publish(_ entries: [File]) {
		let ids = Set(entries.compactMap(\.savedID))
		for file in files {
			if let id = file.savedID, !ids.contains(id) { removed?(id) }
		}
		if files != entries { files = entries }
		if let data = try? PropertyListEncoder().encode(entries), defaults.data(forKey: preference) != data {
			defaults.set(data, forKey: preference)
		}
		guard root != nil else { return }
		registered = registered.filter { ids.contains($0.key) }
		for file in entries where file.hasSource {
			guard let id = file.savedID, registered[id] == nil else { continue }
			registered[id] = try? StylesheetFilePresenter.Registration(file: file) { [weak self] in
				Task { @MainActor in await self?.refresh() }
			}
		}
	}

	private func finish(_ ticket: Int) {
		guard revision == ticket else { return }
		busy = false
		writeTask = nil
		if refreshAgain {
			refreshAgain = false
			Task { [weak self] in await self?.refresh() }
		}
	}

	func refresh() async {
		guard let root, !suspended, available() else { return }
		guard !busy else { refreshAgain = true; return }
		busy = true
		let ticket = revision
		defer { finish(ticket) }
		let storage = StylesheetStorage(root: root)
		let task = Task { [weak self, files] in
			do {
				let result = try await Self.reconcile(storage, previous: files)
				guard let self, revision == ticket, available(), !Task.isCancelled else { return }
				publish(result.0)
				problem = result.1
			} catch {
				guard let self, revision == ticket else { return }
				problem = error.localizedDescription
			}
		}
		refreshTask = task
		await task.value
		if ticket == revision { refreshTask = nil }
	}

	@concurrent private static func reconcile(_ storage: StylesheetStorage, previous: [File]) async throws -> ([File], String?) {
		guard FileManager.default.fileExists(atPath: storage.root.path) else { throw Failure.unavailable }
		let snapshot = try storage.load()
		var problem = snapshot.problem?.localizedDescription
		var pending = Dictionary(uniqueKeysWithValues: snapshot.entries.map { ($0.id, $0) })
		var result = [File]()
		let missingFolder = !FileManager.default.fileExists(atPath: storage.folder.path)
		for var file in previous {
			try Task.checkCancellation()
			guard let id = file.savedID else { continue }
			let stored = pending.removeValue(forKey: id)
			if stored == nil && (snapshot.problem != nil || file.sourceDigest != nil || !file.hasSource) {
				// An incomplete query is not a deletion. Never republish a removed style.
				if snapshot.problem != nil || missingFolder { result.append(file) }
				continue
			}
			if let stored { file = File(snapshot: stored, source: file) }
			if file.hasSource {
				do {
					let source = try file.portable()
					let digest = File.digest(source.css)
					if source.css == stored?.css {
						file.sourceDigest = digest
					} else if stored == nil || stored.map({ File.digest($0.css) }) == file.sourceDigest {
						try Task.checkCancellation()
						try storage.write(source, replacing: stored)
						file.snapshot = source
						file.sourceDigest = digest
					} else if file.sourceDigest != digest {
						problem = String(localized: "The original CSS file and the saved style both changed. Import the file again to use its changes.")
					}
				} catch is CancellationError { throw CancellationError() }
				catch let error as File.Failure {
					if stored == nil { problem = error.localizedDescription }
				} catch { problem = error.localizedDescription }
			}
			result.append(file)
		}
		for entry in snapshot.entries where pending[entry.id] != nil {
			result.append(File(snapshot: entry, source: nil))
		}
		return (result, problem)
	}

	func save(_ file: File, importing: Bool) async throws {
		guard let id = file.savedID else { throw File.RenameFailure.missing }
		let ticket = revision
		await refreshTask?.value
		guard ticket == revision else { throw Failure.changed }
		let existing = files.first { $0.savedID == id }
		guard existing?.snapshot == file.snapshot else { throw Failure.changed }
		try await change(file, importing: importing, removing: false)
	}

	func remove(_ file: File) async throws {
		let ticket = revision
		await refreshTask?.value
		guard ticket == revision, files.contains(file) else { throw Failure.changed }
		try await change(file, importing: false, removing: true)
	}

	private func change(_ file: File, importing: Bool, removing: Bool) async throws {
		try Task.checkCancellation()
		guard !busy, !suspended, available() else { throw Failure.unavailable }
		guard let id = file.savedID else { throw File.RenameFailure.missing }
		busy = true
		let ticket = revision
		defer { finish(ticket) }
		var updated = file
		if let root {
			let storage = StylesheetStorage(root: root)
			do {
				let task = Task { try await Self.commit(file, to: storage, importing: importing, removing: removing) }
				writeTask = task
				updated = try await withTaskCancellationHandler {
					try await task.value
				} onCancel: { task.cancel() }
			} catch {
				if ticket == revision { refreshAgain = true }
				throw error
			}
		}
		guard ticket == revision, available() else { throw Failure.unavailable }
		registered[id] = nil
		var next = files
		if removing { next.removeAll { $0.savedID == id } }
		else if let index = next.firstIndex(where: { $0.savedID == id }) { next[index] = updated }
		else { next.append(updated) }
		problem = nil
		publish(next)
	}

	@concurrent private static func commit(_ file: File, to storage: StylesheetStorage,
		importing: Bool, removing: Bool) async throws -> File {
		if removing {
			if let previous = file.snapshot { try storage.delete(previous) }
			else if file.sourceDigest != nil || !file.hasSource { throw Failure.unavailable }
			return file
		}
		var updated = file
		let entry: PortableStylesheet
		if !importing, let previous = file.snapshot {
			entry = PortableStylesheet(id: previous.id, name: file.displayName ?? file.filename,
				description: file.styleDescription, css: previous.css)
		} else {
			entry = try updated.portable()
			updated.sourceDigest = File.digest(entry.css)
		}
		try storage.write(entry, replacing: file.snapshot)
		updated.snapshot = entry
		return updated
	}
}
