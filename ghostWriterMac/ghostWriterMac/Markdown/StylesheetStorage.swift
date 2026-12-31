import Foundation

nonisolated struct StylesheetStorage: Sendable {
	typealias Entry = PortableStylesheet
	static let folderName = "CSS Stylesheets"
	private static let marker = ".ghostwriter-css"
	// Allow embedded images, but bound the amount read from an untrusted JSON file.
	static let limit = 16 * 1024 * 1024
	let root: URL
	var folder: URL { root.appendingPathComponent(Self.folderName, isDirectory: true) }

	enum Failure: LocalizedError {
		case collision, invalid, changed, duplicate, unavailable, tooLarge

		var errorDescription: String? {
			switch self {
			case .collision: String(localized: "CSS Stylesheets is already in use. Rename that folder in the Library.")
			case .invalid: String(localized: "Could not read a CSS stylesheet. Import the original file again.")
			case .changed: String(localized: "This style changed elsewhere. Reopen it before editing.")
			case .duplicate: CustomStylesheet.RenameFailure.duplicate.localizedDescription
			case .unavailable: String(localized: "Could not access the style. Check the selected Library in Settings.")
			case .tooLarge: String(localized: "Choose a smaller CSS file or reduce the size of embedded images.")
			}
		}
	}

	struct Snapshot: Sendable {
		var entries = [Entry]()
		var locations = [UUID: URL]()
		var problem: (any Error)?
	}

	private static func original(_ name: String) -> String {
		name.hasPrefix(".") && name.hasSuffix(".icloud") ? String(name.dropFirst().dropLast(7)) : name
	}

	static func isStorageItem(_ filename: String) -> Bool {
		let name = original(filename)
		return name == marker || Entry.recognizes(name)
	}

	private static func regular(_ url: URL) throws -> Bool {
		let info = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
		return info.isSymbolicLink == false && info.isRegularFile == true
	}

	// A user's folder with the same name is never claimed, even when empty.
	private static func contents(_ directory: URL) throws -> [URL] {
		let info = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
		guard info.isSymbolicLink == false, info.isDirectory == true else { throw Failure.collision }
		let files = try FileManager.default.contentsOfDirectory(at: directory,
			includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey])
		// iCloud can deliver the first style or its placeholder before the marker.
		guard files.contains(where: { isStorageItem($0.lastPathComponent) }) else { throw Failure.collision }
		for file in files where file.lastPathComponent != ".DS_Store" {
			guard isStorageItem(file.lastPathComponent), try regular(file) else { throw Failure.collision }
		}
		return files
	}

	static func managed(_ url: URL) -> Bool {
		url.lastPathComponent == folderName && (try? contents(url)) != nil
	}

	private static func read(_ url: URL) throws -> Entry {
		guard try regular(url) else { throw Failure.invalid }
		try DocumentAvailability.requireLocal(url)
		let data = try BoundedFile.read(url, maximumBytes: limit)
		let entry = try JSONDecoder().decode(Entry.self, from: data)
		let name = url.lastPathComponent
		guard Entry.recognizes(name) else { throw Failure.invalid }
		if UUID(uuidString: String(name.dropLast(Entry.suffix.count))) != nil,
			name != entry.legacyFilename { throw Failure.invalid }
		return try entry.validated()
	}

	private static func snapshot(in directory: URL) throws -> Snapshot {
		var result = Snapshot()
		let files = try contents(directory).sorted { $0.lastPathComponent < $1.lastPathComponent }
		var ambiguous = Set<UUID>()
		for file in files {
			try Task.checkCancellation()
			let name = original(file.lastPathComponent)
			guard name.hasSuffix(Entry.suffix) else { continue }
			do {
				if name != file.lastPathComponent {
					if try directory.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem == true {
						try FileManager.default.startDownloadingUbiquitousItem(at: directory.appendingPathComponent(name))
					}
					throw Failure.unavailable
				}
				let entry = try read(file)
				guard result.locations[entry.id] == nil, !ambiguous.contains(entry.id) else {
					ambiguous.insert(entry.id)
					result.locations[entry.id] = nil
					result.entries.removeAll { $0.id == entry.id }
					throw Failure.invalid
				}
				result.locations[entry.id] = file
				guard !result.entries.contains(where: { $0.name.caseInsensitiveCompare(entry.name) == .orderedSame })
					else { throw Failure.duplicate }
				result.entries.append(entry)
			} catch is CancellationError { throw CancellationError() }
			catch { result.problem = result.problem ?? error }
		}
		return result
	}

	func load() throws -> Snapshot {
		try Task.checkCancellation()
		guard FileManager.default.fileExists(atPath: folder.path) else {
			guard !hasPendingFolder else { throw Failure.unavailable }
			return Snapshot()
		}
		var error: NSError?
		var result: Result<Snapshot, Error>?
		NSFileCoordinator().coordinate(readingItemAt: folder, options: [], error: &error) { directory in
			result = Result { try Self.snapshot(in: directory) }
		}
		if let error { throw error }
		guard let result else { throw Failure.unavailable }
		return try result.get()
	}

	private var hasPendingFolder: Bool {
		FileManager.default.fileExists(atPath: root.appendingPathComponent("." + Self.folderName + ".icloud").path)
	}

	// Coordinate sibling name checks and the change together, including first creation.
	private func update(create: Bool, _ action: (URL, Snapshot, NSFileCoordinator) throws -> Void) throws {
		try Task.checkCancellation()
		try CoordinatedFileAccess.coordinatedWrite(folder) { directory, coordinator in
			let files = FileManager.default
			if !files.fileExists(atPath: directory.path) {
				guard !hasPendingFolder else { throw Failure.unavailable }
				guard create else { throw Failure.changed }
				try files.createDirectory(at: directory, withIntermediateDirectories: false)
				try Data("1".utf8).write(to: directory.appendingPathComponent(Self.marker), options: .withoutOverwriting)
			}
			let snapshot = try Self.snapshot(in: directory)
			if let problem = snapshot.problem { throw problem }
			try Task.checkCancellation()
			try action(directory, snapshot, coordinator)
		}
	}

	func write(_ entry: Entry, replacing previous: Entry? = nil) throws {
		let data = try entry.encoded()
		try update(create: previous == nil) { directory, snapshot, coordinator in
			let entries = snapshot.entries
			let current = entries.first { $0.id == entry.id }
			guard current == previous else { throw Failure.changed }
			guard !entries.contains(where: { $0.id != entry.id && $0.name.caseInsensitiveCompare(entry.name) == .orderedSame })
				else { throw Failure.duplicate }
			let source = snapshot.locations[entry.id]
			let file = try StyleFilename.destination(for: entry.name, suffix: Entry.suffix, in: directory, replacing: source)
			try StyleFilename.save(data, to: file, replacing: source, coordinator: coordinator)
			guard try Self.read(file) == entry else { throw Failure.invalid }
		}
	}

	func delete(_ entry: Entry) throws {
		try update(create: false) { _, snapshot, _ in
			guard snapshot.entries.contains(entry), let file = snapshot.locations[entry.id] else { throw Failure.changed }
			try FileManager.default.removeItem(at: file)
		}
	}

	// Retrying a partial transfer skips identical copies. Never guess which revision wins.
	func merge(_ incoming: [Entry]) throws {
		guard !incoming.isEmpty else { return }
		try update(create: true) { directory, snapshot, _ in
			var combined = snapshot.entries
			var pending = [(URL, Data)]()
			for entry in incoming {
				try Task.checkCancellation()
				if let existing = combined.first(where: { $0.id == entry.id }) {
					guard existing == entry else { throw Failure.changed }
					continue
				}
				guard !combined.contains(where: { $0.name.caseInsensitiveCompare(entry.name) == .orderedSame })
					else { throw Failure.duplicate }
				let target = try StyleFilename.destination(for: entry.name, suffix: Entry.suffix,
					in: directory, reserved: pending.map { $0.0 })
				pending.append((target, try entry.encoded()))
				combined.append(entry)
			}
			for (file, data) in pending {
				try Task.checkCancellation()
				try data.write(to: file, options: .withoutOverwriting)
				guard try BoundedFile.read(file, maximumBytes: Self.limit) == data else { throw Failure.invalid }
			}
		}
	}
}
