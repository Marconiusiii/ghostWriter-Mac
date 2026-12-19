import Foundation
import Observation

nonisolated struct ProjectFolder: Codable, Identifiable, Equatable, Sendable {
	let id: UUID
	let path: String
	private let bookmark: Data

	enum Failure: LocalizedError {
		case unrelated, unavailable, noFolder
		var errorDescription: String? {
			switch self {
			case .unrelated: "Choose the folder containing this document or one of its parent folders."
			case .unavailable: "Could not access the project folder. Choose the folder again."
			case .noFolder: "Choose a project folder for this document."
			}
		}
	}

	init(_ url: URL, containing document: URL? = nil, id: UUID = UUID()) throws {
		guard url.isFileURL, (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
		else { throw Failure.unavailable }
		let root = url.resolvingSymlinksInPath().standardizedFileURL
		if let document {
			guard (try? ProjectResourceResolver(document: document, folder: root)) != nil else {
				throw Failure.unrelated
			}
		}
		self.id = id
		path = root.path
		do {
			bookmark = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
											includingResourceValuesForKeys: nil, relativeTo: nil)
		} catch { throw Failure.unavailable }
	}

	var components: [String] { (path as NSString).pathComponents }

	// Keep the scope alive through the file read or the handoff to AppKit.
	final class Access: Sendable {
		let root: URL
		let current: ProjectFolder
		private let grant: URL?

		init(root: URL, current: ProjectFolder, grant: URL?) {
			self.root = root
			self.current = current
			self.grant = grant
		}

		deinit { grant?.stopAccessingSecurityScopedResource() }
	}

	func access() throws -> Access {
		var stale = false
		guard let url = try? URL(resolvingBookmarkData: bookmark,
								options: [.withSecurityScope, .withoutUI, .withoutMounting],
								relativeTo: nil, bookmarkDataIsStale: &stale)
		else { throw Failure.unavailable }
		let granted = url.startAccessingSecurityScopedResource()
		var transferred = false
		defer { if granted && !transferred { url.stopAccessingSecurityScopedResource() } }
		guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
				FileManager.default.isReadableFile(atPath: url.path)
		else { throw Failure.unavailable }
		let root = url.resolvingSymlinksInPath().standardizedFileURL
		let current = stale || root.path != path ? try ProjectFolder(url, id: id) : self
		transferred = true
		return Access(root: root, current: current, grant: granted ? url : nil)
	}

	func withAccess<T>(_ work: (URL, ProjectFolder) throws -> T) throws -> T {
		let access = try access()
		return try withExtendedLifetime(access) { try work(access.root, access.current) }
	}
}

@MainActor @Observable final class ProjectFolderStore {
	private let defaults: UserDefaults
	private static let key = "projectFolderBookmarks"
	private(set) var folders: [ProjectFolder]
	private(set) var unavailable: Set<UUID> = []

	init(defaults: UserDefaults) {
		self.defaults = defaults
		folders = defaults.data(forKey: Self.key).flatMap {
			try? PropertyListDecoder().decode([ProjectFolder].self, from: $0)
		} ?? []
	}

	private func persist() {
		if folders.isEmpty {
			defaults.removeObject(forKey: Self.key)
		} else if let data = try? PropertyListEncoder().encode(folders) {
			defaults.set(data, forKey: Self.key)
		}
	}

	@discardableResult
	func add(_ url: URL, containing document: URL? = nil) async throws -> UUID {
		let folder = try await Task.detached(priority: .userInitiated) {
			try ProjectFolder(url, containing: document)
		}.value
		if let index = folders.firstIndex(where: { $0.path == folder.path }) {
			unavailable.remove(folders[index].id)
			folders[index] = folder
		} else {
			folders.append(folder)
		}
		persist()
		return folder.id
	}

	func remove(_ id: UUID) {
		folders.removeAll { $0.id == id }
		unavailable.remove(id)
		persist()
	}

	// Never restore an entry that was removed or replaced while resolving a bookmark.
	private func update(_ old: ProjectFolder, to current: ProjectFolder?) {
		guard let index = folders.firstIndex(of: old) else { return }
		guard let current else {
			unavailable.insert(old.id)
			return
		}
		unavailable.remove(old.id)
		if old != current {
			folders[index] = current
			persist()
		}
	}

	func renew(_ bookmarks: [UUID: ProjectFolder], from snapshot: [ProjectFolder]) {
		for old in snapshot {
			if let current = bookmarks[old.id] { update(old, to: current) }
		}
	}

	func refresh() async {
		for folder in folders {
			guard !Task.isCancelled else { return }
			let current = await Task.detached {
				try? folder.withAccess { _, current in current }
			}.value
			update(folder, to: current)
		}
	}

	func withResources<T: Sendable>(for session: EditorSession,
									_ work: @escaping @Sendable (ProjectResourceResolver) throws -> T) async throws -> T {
		guard !session.closed, let document = session.externalURL else { throw ProjectFolder.Failure.noFolder }
		let directory = document.deletingLastPathComponent().pathComponents
		// A selected parent also covers references between two nested project folders.
		let candidates = folders.filter { directory.starts(with: URL(fileURLWithPath: $0.path, isDirectory: true).pathComponents) }
			.sorted { $0.path.count < $1.path.count }
		for folder in candidates {
			guard folders.contains(folder) else { continue }
			let result = await Task.detached(priority: .userInitiated) {
				try? folder.withAccess { root, current in
					return (current, Result {
						let resolver = try ProjectResourceResolver(document: document, folder: root)
						return try work(resolver)
					})
				}
			}.value
			guard !session.closed, session.externalURL == document, folders.contains(folder)
			else { throw ProjectFolder.Failure.noFolder }
			update(folder, to: result?.0)
			if let result { return try result.1.get() }
		}
		throw candidates.isEmpty ? ProjectFolder.Failure.noFolder : ProjectFolder.Failure.unavailable
	}
}
