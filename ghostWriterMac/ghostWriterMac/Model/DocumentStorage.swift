import Foundation
nonisolated enum DocumentStorageKey {
	// Foundation only folds /private/tmp and /private/var into their shorter
	// paths when the item exists. A Library root may still need to be created.
	static func normalized(_ url: URL) -> URL {
		let standard = url.standardizedFileURL
		guard standard.path.hasPrefix("/private/") else { return standard }
		var ancestor = standard
		var missing = [String]()
		while ancestor.path != "/", !FileManager.default.fileExists(atPath: ancestor.path) {
			missing.append(ancestor.lastPathComponent)
			ancestor.deleteLastPathComponent()
		}
		guard !missing.isEmpty else { return standard }
		return ancestor.standardizedFileURL.appendingPathComponent(missing.reversed().joined(separator: "/"),
																isDirectory: url.hasDirectoryPath)
	}

	static func key(for url: URL, relativeTo root: URL) -> String {
		let standardizedURL = normalized(url)
		let standardizedRoot = normalized(root)
		let rootComponents = standardizedRoot.pathComponents
		let urlComponents = standardizedURL.pathComponents
		guard urlComponents.starts(with: rootComponents),
				urlComponents.count > rootComponents.count else {
			return key(for: url)
		}
		return urlComponents.dropFirst(rootComponents.count)
			.joined(separator: "/")
	}

	static func key(for url: URL) -> String {
		let components = url.standardizedFileURL.pathComponents

		if let deletedIndex = components.lastIndex(of: "Recently Deleted"),
			deletedIndex + 1 < components.count {
			return components[deletedIndex...].joined(separator: "/")
		}

		return url.lastPathComponent
	}
}

enum LibraryError: LocalizedError {
	case invalidName, exists, invalidLocation, changed

	var errorDescription: String? {
		switch self {
		case .invalidName: String(localized: "Choose a name without slashes, colons, or a leading period.")
		case .exists: String(localized: "That name is in use. Choose a different name.")
		case .invalidLocation: String(localized: "Choose another folder in the Library.")
		case .changed: String(localized: "The file changed on disk. Choose Save a Copy to keep your edits in another document.")
		}
	}
}

struct DocumentStorage {
	let root: URL
	let cloud: Bool
	var name: String { cloud ? String(localized: "iCloud Drive") : String(localized: "On My Mac") }

	nonisolated static let containerID = "iCloud.com.marconius.ghostwritermarkdown"

	nonisolated static func cloudRoot() throws -> URL {
		let files = FileManager.default
		guard files.ubiquityIdentityToken != nil else { throw DocumentAvailability.signedOut }
		guard let container = files.url(forUbiquityContainerIdentifier: containerID) else {
			throw DocumentAvailability.unavailable
		}
		return container.appendingPathComponent("Documents", isDirectory: true)
	}

	init(root: URL, cloud: Bool = false) {
		self.cloud = cloud
		// Directory enumeration resolves aliases such as /var and /private/var.
		self.root = DocumentStorageKey.normalized(URL(fileURLWithPath: root.path, isDirectory: true))
	}

	private let files = FileManager.default
	var trash: URL { root.appendingPathComponent("Recently Deleted", isDirectory: true) }
	static var local: DocumentStorage {
		DocumentStorage(root: URL.documentsDirectory.appendingPathComponent("ghostWriter", isDirectory: true))
	}

	func prepare() throws {
		try files.createDirectory(at: root, withIntermediateDirectories: true)
		try files.createDirectory(at: trash, withIntermediateDirectories: true)
	}

	func items(in folder: URL) throws -> [URL] {
		let keys = Document.resourceKeys.union([.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
		let entries = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
													options: [.skipsHiddenFiles])
		let visible = try entries.map(\.standardizedFileURL).filter { url in
			let values = try url.resourceValues(forKeys: keys)
			guard values.isSymbolicLink != true, url.path != trash.path else { return false }
			if folder.standardizedFileURL.path == root.path, WordStylesheetLoader.managed(url) || PresentationStyleStorage.managed(url) { return false }
			return (values.isDirectory == true && !DocumentAssetNaming.managed(url)) ||
				(values.isRegularFile == true && Document.isLibraryFile(url))
		}
		return Document.nameOrder(visible)
	}

	func scan(_ folder: URL, documents: inout [URL]) throws -> [LibraryFolder] {
		var result: [LibraryFolder] = []
		for url in try items(in: folder) {
			if url.hasDirectoryPath {
				let nested = try scan(url, documents: &documents)
				result.append(LibraryFolder(id: url, children: nested.isEmpty ? nil : nested))
			} else {
				documents.append(url)
			}
		}
		return result
	}

	// Imported files always get a new name, even when the source folder is the destination.
	nonisolated static func importDestination(for source: URL, in folder: URL) throws -> URL {
		guard folder.isFileURL, folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents == folder.standardizedFileURL.pathComponents,
			try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw DocumentImporter.Failure.write }
		var stem = source.deletingPathExtension().lastPathComponent
			.trimmingCharacters(in: .whitespacesAndNewlines)
			.trimmingCharacters(in: CharacterSet(charactersIn: "."))
			.replacingOccurrences(of: ":", with: "-")
		if stem.isEmpty { stem = String(localized: "Untitled") }
		while stem.utf8.count > 240 { stem.removeLast() }
		var number = 1
		while true {
			try Task.checkCancellation()
			let suffix = number == 1 ? "" : " \(number)"
			let file = folder.appendingPathComponent(stem + suffix + ".md", isDirectory: false)
			if !FileManager.default.fileExists(atPath: file.path),
				(try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) == nil { return file }
			number += 1
		}
	}

	func destination(_ name: String, in parent: URL, folder: Bool, unique: Bool = false,
					preserving source: URL? = nil) throws -> URL {
		let parent = parent.standardizedFileURL
		var stem = name.trimmingCharacters(in: .whitespacesAndNewlines)
		let ending = folder ? "" : "." + (source?.pathExtension ?? "md")
		if !folder, stem != source?.libraryTitle, stem.lowercased().hasSuffix(ending.lowercased()) {
			stem.removeLast(ending.count)
		}
		guard !stem.isEmpty, !stem.hasPrefix("."), !stem.contains("/"), !stem.contains(":"),
				stem.rangeOfCharacter(from: .controlCharacters) == nil else { throw LibraryError.invalidName }
		let resolved = parent.resolvingSymlinksInPath().standardizedFileURL
		guard resolved.pathComponents.starts(with: root.resolvingSymlinksInPath().standardizedFileURL.pathComponents)
		else { throw LibraryError.invalidLocation }
		var number = 1
		while true {
			let suffix = number == 1 ? "" : " \(number)"
			let url = parent.appendingPathComponent(stem + suffix + ending, isDirectory: folder)
			if !files.fileExists(atPath: url.path) { return url }
			guard unique else { throw LibraryError.exists }
			number += 1
		}
	}

	func create(_ name: String, in parent: URL, folder: Bool) throws -> URL {
		let url = try destination(name, in: parent, folder: folder)
		if folder {
			try files.createDirectory(at: url, withIntermediateDirectories: false)
		} else {
			try CoordinatedFileAccess.write(url) { try Data().write(to: $0, options: .withoutOverwriting) }
		}
		return url
	}

	func relocate(_ url: URL, to parent: URL, name: String, unique: Bool = false, changed: (DocumentAssets.Plan) -> Void = { _ in }) throws -> URL {
		guard !parent.pathComponents.starts(with: url.pathComponents) else { throw LibraryError.invalidLocation }
		let target = try destination(name, in: parent, folder: url.hasDirectoryPath, unique: unique, preserving: url)
		try DocumentAssets.move(url, to: target, changed: changed)
		return target
	}

	func discard(_ url: URL, to exact: URL? = nil, original: URL? = nil) throws -> URL {
		let target = try exact ?? destination(url.libraryTitle, in: trash, folder: url.hasDirectoryPath, unique: true, preserving: url)
		guard target.deletingLastPathComponent() == trash else { throw LibraryError.invalidLocation }
		let record = DeletedItemRecord(originalRelativePath: DocumentStorageKey.key(for: original ?? url, relativeTo: root))
		let sidecar = DeletedItemRecord.file(for: target)
		try JSONEncoder().encode(record).write(to: sidecar, options: .withoutOverwriting)
		do { try DocumentAssets.move(url, to: target) }
		catch {
			try? files.removeItem(at: sidecar)
			throw error
		}
		return target
	}

	func originalLocation(of url: URL) -> URL? {
		let sidecar = DeletedItemRecord.file(for: url)
		let record = try? JSONDecoder().decode(DeletedItemRecord.self, from: Data(contentsOf: sidecar))
		return record.map { root.appendingPathComponent($0.originalRelativePath, isDirectory: url.hasDirectoryPath) }
	}

	func restore(_ url: URL, folders: [URL], to exact: URL? = nil) throws -> URL {
		let sidecar = DeletedItemRecord.file(for: url)
		let original = originalLocation(of: url)
		let parent = folders.first { $0.path == original?.deletingLastPathComponent().path } ?? root
		let target: URL
		if let exact {
			try DocumentAssets.move(url, to: exact)
			target = exact
		} else {
			target = try relocate(url, to: parent, name: original?.libraryTitle ?? url.libraryTitle, unique: true)
		}
		try? files.removeItem(at: sidecar)
		return target
	}

	func purge(_ url: URL) throws {
		guard url.deletingLastPathComponent().path == trash.path else { throw LibraryError.invalidLocation }
		try DocumentAssets.purge(url)
		try? files.removeItem(at: DeletedItemRecord.file(for: url))
	}
}
