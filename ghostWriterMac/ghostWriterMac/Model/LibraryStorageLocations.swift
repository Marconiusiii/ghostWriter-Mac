import Foundation

extension DocumentStorage {
	func contains(_ url: URL) -> Bool {
		url.path == root.path || url.path.hasPrefix(root.path + "/")
	}

	func copyFolder(_ folder: URL, to destination: URL) throws {
		var error: NSError?
		var result: Result<Void, Error>?
		NSFileCoordinator().coordinate(readingItemAt: folder, options: [],
			writingItemAt: destination, options: [], error: &error) { source, target in
			result = Result { try FileManager.default.copyItem(at: source, to: target) }
		}
		if let error { throw error }
		guard let result else { throw CocoaError(.fileWriteUnknown) }
		try result.get()
	}
}

extension DocumentStore {
	var locations: [DocumentStorage] {
		if let cloudStorage { return [cloudStorage, local] }
		return [storage]
	}

	func isRoot(_ url: URL) -> Bool {
		locations.contains { $0.root.path == url.path }
	}

	func library(for url: URL) throws -> DocumentStorage {
		guard let owner = locations.first(where: { $0.contains(url.standardizedFileURL) }) else {
			throw LibraryError.invalidLocation
		}
		return owner
	}

	func deletedTitle(_ url: URL) -> String {
		guard let location = locations.first(where: { $0.contains(url) }) else { return url.libraryTitle }
		return "\(url.libraryTitle), \(location.name)"
	}

	func folderTitle(_ folder: URL) -> String {
		locations.first { $0.root.path == folder.path }?.name ?? folder.libraryTitle
	}

	func folderName(_ folder: URL) -> String {
		guard let owner = try? library(for: folder) else { return folder.libraryTitle }
		if folder.path == owner.root.path { return owner.name }
		let path = DocumentStorageKey.key(for: folder, relativeTo: owner.root)
		return locations.count == 1 ? path : owner.name + " / " + path
	}

	var cloudSessions: [EditorSession] {
		guard let cloudStorage else { return [] }
		return editorSessions.library.compactMap { cloudStorage.contains($0.url) ? $0.session : nil }
	}
}
