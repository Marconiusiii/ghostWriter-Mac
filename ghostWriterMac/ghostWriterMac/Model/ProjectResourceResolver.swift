import Foundation

// Use only while the project's security scope is open. The document determines
// the starting directory; the authorized folder determines the outer boundary.
nonisolated struct ProjectResourceResolver: Sendable {
	enum Failure: Error {
		case invalidReference, outsideProject, unavailable
	}

	private let root: URL
	private let directory: URL

	init(document: URL, folder: URL) throws {
		let root = folder.resolvingSymlinksInPath().standardizedFileURL
		let file = document.resolvingSymlinksInPath().standardizedFileURL
		guard document.isFileURL, folder.isFileURL,
				file.deletingLastPathComponent().pathComponents.starts(with: root.pathComponents)
		else { throw Failure.outsideProject }
		self.root = root
		directory = file.deletingLastPathComponent()
	}

	func resolve(_ reference: String) throws -> URL {
		// Separate URL syntax before decoding so encoded # and ? remain filename characters.
		let path = reference.prefix { $0 != "#" && $0 != "?" }
		guard let decoded = String(path).removingPercentEncoding, !decoded.isEmpty,
				!decoded.hasPrefix("/"), !decoded.contains("\\"), !decoded.hasSuffix("/"),
				!decoded.contains(":"), decoded.rangeOfCharacter(from: .controlCharacters) == nil
		else { throw Failure.invalidReference }

		var current = directory
		for part in decoded.split(separator: "/") {
			if part == "." { continue }
			if part == ".." {
				guard current.pathComponents.count > root.pathComponents.count else { throw Failure.outsideProject }
				current.deleteLastPathComponent()
			} else {
				current.appendPathComponent(String(part))
				current = current.resolvingSymlinksInPath().standardizedFileURL
			}
			guard current.pathComponents.starts(with: root.pathComponents) else { throw Failure.outsideProject }
		}
		guard (try? current.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
			throw Failure.unavailable
		}
		return current
	}
}
