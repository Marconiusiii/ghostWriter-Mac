import Foundation

nonisolated struct PresentationStyleStorage: Sendable {
	typealias Entry = PresentationStyleFile
	static let folderName = "PowerPoint Styles"
	static let limit = 256 * 1024
	private static let marker = ".ghostwriter-styles"
	let root: URL
	var folder: URL { root.appendingPathComponent(Self.folderName, isDirectory: true) }

	enum Failure: LocalizedError {
		case collision, invalid, changed, unavailable
		var errorDescription: String? {
			switch self {
			case .collision: String(localized: "PowerPoint Styles is already in use. Rename that folder in the Library.")
			case .invalid: "Could not read a PowerPoint style. Check the file or update ghostWriter."
			case .changed: String(localized: "This style changed elsewhere. Reopen it before editing.")
			case .unavailable: String(localized: "Could not access the style. Check the selected Library in Settings.")
			}
		}
	}

	static func readableName(_ name: String) -> Bool {
		let suffix = StyleFilename.presentationSuffix
		return name.hasSuffix(suffix) && !name.hasPrefix(".") &&
			!name.dropLast(suffix.count).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
	}

	static func managed(_ url: URL) -> Bool {
		guard url.lastPathComponent == folderName,
			let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]),
			values.isSymbolicLink == false, values.isDirectory == true,
			let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
		else { return false }
		var recognized = false
		for item in items {
			let name = item.lastPathComponent
			if name == ".DS_Store" { continue }
			guard let info = try? item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
				info.isRegularFile == true, info.isSymbolicLink == false else { return false }
			let actual = originalName(name)
			if actual == marker { recognized = true; continue }
			guard readableName(actual) || (actual.hasSuffix(".json") && UUID(uuidString: String(actual.dropLast(5))) != nil) else { return false }
			recognized = true
		}
		return recognized
	}

	private static func originalName(_ name: String) -> String {
		name.hasPrefix(".") && name.hasSuffix(".icloud") ? String(name.dropFirst().dropLast(7)) : name
	}

	private func prepare(_ folder: URL) throws {
		let fm = FileManager.default
		if fm.fileExists(atPath: folder.path) {
			guard Self.managed(folder) else { throw Failure.collision }
		} else {
			try fm.createDirectory(at: folder, withIntermediateDirectories: false)
			try Data("1".utf8).write(to: folder.appendingPathComponent(Self.marker), options: .withoutOverwriting)
		}
	}

	private func read(_ file: URL) throws -> Entry {
		let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
		guard info.isRegularFile == true, info.isSymbolicLink == false,
			let entry = try? JSONDecoder().decode(Entry.self, from: BoundedFile.read(file, maximumBytes: Self.limit)),
			Self.readableName(file.lastPathComponent) || file.lastPathComponent == entry.id + ".json" else { throw Failure.invalid }
		return try entry.validated()
	}

	struct Snapshot: Sendable {
		var entries = [Entry]()
		var locations = [String: URL]()
		var problem: String?
	}

	func load() throws -> Snapshot {
		try snapshot(in: folder, coordinatingReads: true)
	}

	private func snapshot(in folder: URL, coordinatingReads: Bool) throws -> Snapshot {
		var result = Snapshot()
		let fm = FileManager.default
		guard fm.fileExists(atPath: folder.path) else { return result }
		guard Self.managed(folder) else { throw Failure.collision }
		var ambiguous = Set<String>()
		for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
			let name = Self.originalName(file.lastPathComponent)
			guard name.hasSuffix(".json") else { continue }
			do {
				if name != file.lastPathComponent {
					try fm.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(name))
					throw DocumentAvailability.downloading("PowerPoint styles")
				}
				try DocumentAvailability.requireLocal(file)
				var error: NSError?
				var entry: Result<Entry, Error>?
				if coordinatingReads {
					NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &error) { url in
						entry = Result { try read(url) }
					}
				} else {
					entry = Result { try read(file) }
				}
				if let error { throw error }
				guard let entry else { throw Failure.unavailable }
				let value = try entry.get()
				guard result.locations[value.id] == nil, !ambiguous.contains(value.id) else {
					ambiguous.insert(value.id)
					result.locations[value.id] = nil
					result.entries.removeAll { $0.id == value.id }
					throw Failure.invalid
				}
				result.locations[value.id] = file
				result.entries.append(value)
			} catch { result.problem = error.localizedDescription }
		}
		return result
	}

	// Compare the previous version inside the coordinated operation. An open
	// editor must never replace a newer copy from another device.
	func write(_ entry: Entry, replacing previous: Entry? = nil) throws {
		let data = try entry.encoded()
		try Task.checkCancellation()
		guard previous == nil || previous?.id == entry.id else { throw Failure.changed }
		try CoordinatedFileAccess.coordinatedWrite(folder) { directory, coordinator in
			if !FileManager.default.fileExists(atPath: directory.path) {
				guard previous == nil else { throw Failure.changed }
				guard !FileManager.default.fileExists(atPath: root.appendingPathComponent("." + Self.folderName + ".icloud").path)
					else { throw Failure.unavailable }
			}
			try prepare(directory)
			let current = try snapshot(in: directory, coordinatingReads: false)
			guard current.problem == nil else { throw Failure.unavailable }
			guard current.entries.first(where: { $0.id == entry.id }) == previous else { throw Failure.changed }
			let source = current.locations[entry.id]
			let file = try StyleFilename.destination(for: entry.name, suffix: StyleFilename.presentationSuffix,
				in: directory, replacing: source)
			try StyleFilename.save(data, to: file, replacing: source, coordinator: coordinator)
			guard try read(file) == entry else { throw Failure.invalid }
		}
	}

	func delete(_ entry: Entry) throws {
		guard Self.managed(folder), UUID(uuidString: entry.id) != nil else { throw Failure.invalid }
		let snapshot = try load()
		guard snapshot.problem == nil else { throw Failure.unavailable }
		guard let target = snapshot.locations[entry.id] else { throw Failure.changed }
		try CoordinatedFileAccess.write(target, options: .forDeleting) { file in
			try DocumentAvailability.requireLocal(file)
			guard try read(file) == entry else { throw Failure.changed }
			try FileManager.default.removeItem(at: file)
		}
	}

	func merge(_ incoming: [Entry]) throws {
		var existing = try load()
		guard existing.problem == nil else { throw Failure.unavailable }
		for entry in incoming {
			if existing.entries.contains(entry) { continue }
			if existing.entries.contains(where: { $0.id == entry.id && $0.style == entry.style }) { continue }
			var candidate = entry
			if existing.entries.contains(where: { $0.id == candidate.id }) {
				candidate = Entry(name: entry.name, style: entry.style)
			}
			var suffix = 2
			while existing.entries.contains(where: { $0.name.localizedCaseInsensitiveCompare(candidate.name) == .orderedSame }) {
				candidate.name = "\(entry.name) \(suffix)"
				suffix += 1
			}
			try write(candidate)
			existing.entries.append(candidate)
		}
	}
}
