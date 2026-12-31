import Foundation

// Keep the opaque identity on the main actor. Resolving the container can block.
@MainActor struct CloudLibraryAccess {
	var identity: () -> (any NSObjectProtocol)? = { FileManager.default.ubiquityIdentityToken }
	var resolve: () async throws -> URL = {
		try await Task.detached { try DocumentStorage.cloudRoot() }.value
	}
	var startQuery: (NSMetadataQuery) -> Bool = { $0.start() }
}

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

// Presentation only. Keep the session title unchanged for saving and exporting.
struct DocumentWindowTitles {
	let editor: String
	let render: String

	init(_ name: String, location: [String] = []) {
		let prefix = location.isEmpty ? name : ([name] + location).joined(separator: ", ") + ","
		editor = String(localized: "\(prefix) Editor")
		render = String(localized: "\(prefix) Render View")
	}
}

extension DocumentStore {
	func windowTitles(for session: EditorSession, among editors: [EditorSession]) -> DocumentWindowTitles {
		let name = session.title
		guard let file = session.url else { return DocumentWindowTitles(name) }
		let matches = editors.filter { $0 !== session && !$0.closed && $0.title == name }
		guard !matches.isEmpty else { return DocumentWindowTitles(name) }

		func storageName(_ editor: EditorSession) -> String? {
			guard let url = editor.libraryURL else { return nil }
			return locations.first { $0.contains(url) }?.name ?? (editor.cloudDisconnected ? "iCloud Drive" : nil)
		}

		let storage = storageName(session)
		let siblings = matches.filter { storageName($0) == storage }.compactMap(\.url)
		var context = storage.map { [$0] } ?? []
		let parent = file.deletingLastPathComponent()
		if storage == nil || !siblings.isEmpty {
			// Stop at the Library boundary, even when two branches end in the same folder name.
			let root = locations.first { $0.contains(file) }?.root
			let folders = parent.pathComponents.dropFirst(root?.pathComponents.count ?? 1)
			let others = siblings.map { $0.deletingLastPathComponent() }.filter { $0 != parent }
			var depth = 1
			while depth < folders.count && others.contains(where: { $0.pathComponents.suffix(depth) == folders.suffix(depth) }) {
				depth += 1
			}
			if !folders.isEmpty { context.append(folders.suffix(depth).joined(separator: " / ")) }
		}
		let sameFolder = siblings.contains { $0.deletingLastPathComponent() == parent }
		return DocumentWindowTitles(sameFolder ? file.lastPathComponent : name, location: context)
	}
}
