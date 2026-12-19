import Foundation

// This on-disk convention is shared by the Mac and iOS Libraries.
// Names are for readers. Only the manifest identifies files the app created.
nonisolated enum DocumentAssetNaming {
	static let marker = ".ghostwriter-images.json"
	static let legacyPrefix = ".ghostwriter-assets-"

	private struct Manifest: Codable {
		let version: Int
		let files: [String]
	}

	static func legacy(_ name: String) -> Bool {
		name.hasPrefix(legacyPrefix) && UUID(uuidString: String(name.dropFirst(legacyPrefix.count))) != nil
	}

	static func candidate(_ name: String) -> Bool {
		legacy(name) || name.range(of: #"^[\p{L}\p{M}\p{N}._-]+-images(?:-[0-9]+)?$"#, options: .regularExpression) != nil
	}

	private static func component(_ input: String, fallback: String) -> String {
		let base = input.precomposedStringWithCanonicalMapping
			.replacingOccurrences(of: #"[^\p{L}\p{M}\p{N}._-]+"#, with: "-", options: .regularExpression)
			.trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
		var result = ""
		for character in base {
			guard result.utf8.count + String(character).utf8.count <= 190 else { break }
			result.append(character)
		}
		return result.isEmpty ? fallback : result
	}

	static func available(for document: URL, excluding reserved: Set<String> = []) -> String {
		let name = component(document.deletingPathExtension().lastPathComponent, fallback: "Document") + "-images"
		return available(name, in: document.deletingLastPathComponent(), excluding: reserved)
	}

	static func available(_ base: String, in parent: URL, excluding reserved: Set<String> = []) -> String {
		var name = base
		var number = 1
		while reserved.contains(name) || exists(parent.appendingPathComponent(name)) {
			number += 1
			name = "\(base)-\(number)"
		}
		return name
	}

	static func exists(_ url: URL) -> Bool {
		FileManager.default.fileExists(atPath: url.path) ||
			(try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
	}

	static func filename(_ original: String, used: Set<String>) -> String {
		let leaf = (original as NSString).lastPathComponent as NSString
		let ext = component(leaf.pathExtension, fallback: "")
		let suffix = ext.isEmpty || ext.utf8.count > 32 ? "" : "." + ext
		var stem = component(leaf.deletingPathExtension, fallback: "image")
		let generic = stem.range(of: #"^(image|photo|picture)([-_]?[0-9]+)?$"#, options: [.regularExpression, .caseInsensitive]) != nil
		if generic { stem = "image" }
		var index = generic ? used.count + 1 : 1
		let names = Set(used.map { $0.lowercased() })
		while true {
			let name = stem + (generic || index > 1 ? "-\(index)" : "") + suffix
			if !names.contains(name.lowercased()) { return name }
			index += 1
		}
	}

	static func record(_ files: [String]) throws -> Data {
		try JSONEncoder().encode(Manifest(version: 1, files: files.sorted()))
	}

	static func inventory(_ folder: URL) -> Set<String>? {
		guard candidate(folder.lastPathComponent), !legacy(folder.lastPathComponent),
			let info = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
			info.isDirectory == true, info.isSymbolicLink == false else { return nil }
		let url = folder.appendingPathComponent(marker)
		guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
			values.isRegularFile == true, values.isSymbolicLink == false,
			let data = try? BoundedFile.read(url, maximumBytes: 1024 * 1024),
			let record = try? JSONDecoder().decode(Manifest.self, from: data), record.version == 1,
			!record.files.isEmpty, record.files.allSatisfy({
				!$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("/") && !$0.contains("\\") && !$0.contains(":")
			}) else { return nil }
		return Set(record.files)
	}

	static func managed(_ folder: URL) -> Bool {
		legacy(folder.lastPathComponent) || inventory(folder) != nil
	}

	static func readable(_ decoded: String, beside parent: URL) -> Bool {
		let parts = decoded.components(separatedBy: "/")
		guard parts.count >= 2, !parts.contains(".."), !parts.contains("."), !parts.contains(""),
			!decoded.contains("\\") else { return false }
		if parts[0].hasPrefix(legacyPrefix) { return true }
		guard parts.count == 2, candidate(parts[0]) else { return false }
		let folder = parent.appendingPathComponent(parts[0], isDirectory: true)
		return inventory(folder)?.contains(parts[1]) == true &&
			(try? folder.appendingPathComponent(parts[1]).resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false
	}

	// An extra item added in Finder must never travel with or be deleted with the document.
	static func hasExtras(_ folder: URL) throws -> Bool {
		guard let files = inventory(folder) else { return !legacy(folder.lastPathComponent) }
		return try FileManager.default.contentsOfDirectory(atPath: folder.path).contains {
			$0 != marker && !files.contains($0)
		}
	}

	static func copyOwned(_ folder: URL, to target: URL) throws {
		let fm = FileManager.default
		if legacy(folder.lastPathComponent) {
			try fm.copyItem(at: folder, to: target)
			return
		}
		guard let names = inventory(folder) else { throw CocoaError(.fileReadCorruptFile) }
		try fm.createDirectory(at: target, withIntermediateDirectories: false)
		do {
			for name in names {
				let source = folder.appendingPathComponent(name)
				let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
				guard values.isRegularFile == true, values.isSymbolicLink == false else { throw CocoaError(.fileReadInvalidFileName) }
				try fm.copyItem(at: source, to: target.appendingPathComponent(name))
			}
			try record(Array(names)).write(to: target.appendingPathComponent(marker), options: .withoutOverwriting)
		} catch {
			try? fm.removeItem(at: target)
			throw error
		}
	}
}
