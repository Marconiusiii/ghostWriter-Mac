import Foundation

nonisolated enum StyleFilename {
	static let presentationSuffix = ".ghostwriter-ppt.json"

	// Leave room for the leading dot and .icloud suffix of a placeholder.
	static func destination(for name: String, suffix: String, in directory: URL,
		replacing source: URL? = nil, reserved: [URL] = []) throws -> URL {
		let separators = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
		let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))
		let clean = name.components(separatedBy: separators).joined(separator: "-")
			.trimmingCharacters(in: trim).precomposedStringWithCanonicalMapping
		var used = Set<String>()
		for item in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
			if item == source?.lastPathComponent { continue }
			let actual = item.hasPrefix(".") && item.hasSuffix(".icloud") ? String(item.dropFirst().dropLast(7)) : item
			used.insert(actual.lowercased())
		}
		for item in reserved { used.insert(item.lastPathComponent.lowercased()) }
		var number = 1
		while true {
			try Task.checkCancellation()
			let tail = (number == 1 ? "" : " \(number)") + suffix
			var stem = ""
			var remaining = 240 - tail.utf8.count
			for character in clean {
				remaining -= String(character).utf8.count
				guard remaining >= 0 else { break }
				stem.append(character)
			}
			stem = stem.trimmingCharacters(in: trim)
			if stem.isEmpty { stem = "Style" }
			// A bare UUID before the CSS suffix is reserved for legacy identities.
			if UUID(uuidString: stem) != nil { stem = "Style " + stem }
			let filename = stem + tail
			if !used.contains(filename.lowercased()) { return directory.appendingPathComponent(filename) }
			number += 1
		}
	}

	// The caller holds a coordinated write on the containing directory.
	// Move the old bytes first so a failed rename never changes their contents.
	static func save(_ data: Data, to target: URL, replacing source: URL?,
		coordinator: NSFileCoordinator) throws {
		try Task.checkCancellation()
		guard let source else {
			try data.write(to: target, options: .withoutOverwriting)
			return
		}
		let moving = source.lastPathComponent != target.lastPathComponent
		if moving { try CoordinatedFileAccess.moveWithinWrite(source, to: target, coordinator: coordinator) }
		do {
			try data.write(to: target, options: .atomic)
		} catch {
			if moving { try CoordinatedFileAccess.moveWithinWrite(target, to: source, coordinator: coordinator) }
			throw error
		}
	}
}
