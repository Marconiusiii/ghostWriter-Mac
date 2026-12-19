import Foundation

nonisolated struct ProjectResourceResolver: Sendable {
	enum Failure: Error {
		case invalidReference, outsideProject, unavailable
	}

	// Split query and fragment before decoding. A percent-encoded # belongs to the filename.
	struct Reference: Sendable {
		let path: String
		let fileURL: Bool

		init?(_ source: String) {
			let raw = source.prefix { $0 != "#" && $0 != "?" }
			fileURL = raw.lowercased().hasPrefix("file:///")
			let value = fileURL ? raw.dropFirst(7) : raw[...]
			guard !value.isEmpty, let decoded = String(value).removingPercentEncoding,
					!decoded.hasPrefix("//"), !decoded.contains("\\"), !decoded.contains(":"),
					decoded.hasPrefix("/") == value.hasPrefix("/"),
					decoded.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
			path = decoded
		}

		var filename: String { (path as NSString).lastPathComponent }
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
		guard let ref = Reference(reference) else { throw Failure.invalidReference }
		return try Self.resolve(ref, directory: directory, root: root, website: root)
	}

	private static func resolve(_ ref: Reference, directory: URL, root: URL, website: URL) throws -> URL {
		var parts = ref.path.split(separator: "/").map(String.init)
		var current = directory
		if ref.path.hasPrefix("/") {
			let prefix = root.pathComponents.dropFirst()
			if parts.starts(with: prefix) {
				current = root
				parts.removeFirst(prefix.count)
			} else {
				guard !ref.fileURL else { throw Failure.outsideProject }
				current = website
			}
		}
		if ref.path.hasSuffix("/") { parts.append("index.html") }
		for part in parts {
			if part == "." { continue }
			if part == ".." {
				guard current.pathComponents.count > root.pathComponents.count else { throw Failure.outsideProject }
				current.deleteLastPathComponent()
			} else {
				current.appendPathComponent(part)
				current = current.resolvingSymlinksInPath().standardizedFileURL
			}
			guard current.pathComponents.starts(with: root.pathComponents) else { throw Failure.invalidReference }
		}
		guard (try? current.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
			throw Failure.unavailable
		}
		return current
	}

	// An outer authorization can cover ../ without changing the website root.
	struct Project: Sendable {
		let document: URL
		let folders: [ProjectFolder]
		var websiteRoot: URL? = nil

		func file(_ reference: Reference, accessFor: (ProjectFolder) throws -> ProjectFolder.Access = { try $0.access() }) throws -> File {
			let directory = document.deletingLastPathComponent()
			let rooted = reference.path.hasPrefix("/")
			let parts = reference.path.split(separator: "/").map(String.init)
			let absolute = rooted ? folders.filter { parts.starts(with: $0.components.dropFirst()) } : []
			guard !reference.fileURL || !absolute.isEmpty else { throw Failure.outsideProject }
			let containing = folders.filter { directory.pathComponents.starts(with: $0.components) }
			let site: URL?
			if rooted && absolute.isEmpty {
				// Keep the previous most-specific folder behavior until a site is specified.
				let fallback = containing.max { $0.components.count < $1.components.count }
				site = websiteRoot ?? fallback.map { URL(fileURLWithPath: $0.path, isDirectory: true) }
			} else {
				site = nil
			}
			let candidates = absolute.isEmpty ? containing : absolute
			let eligible = candidates.filter { folder in
				guard let site else { return true }
				return site.pathComponents.starts(with: folder.components) &&
					directory.pathComponents.starts(with: site.pathComponents)
			}
			guard !eligible.isEmpty else { throw Failure.outsideProject }
			for folder in eligible.sorted(by: { $0.components.count < $1.components.count }) {
				guard let access = try? accessFor(folder), access.root.pathComponents == folder.components else { continue }
				if let site {
					guard site.resolvingSymlinksInPath().standardizedFileURL.pathComponents == site.pathComponents else {
						throw Failure.invalidReference
					}
				}
				let boundary = site ?? access.root
				let url = try resolve(reference, directory: directory, root: boundary, website: boundary)
				return File(url: url, access: access)
			}
			throw ProjectFolder.Failure.unavailable
		}
	}

	struct File: Sendable {
		let url: URL
		let access: ProjectFolder.Access
	}
}
