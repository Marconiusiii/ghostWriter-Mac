import Foundation

enum ProjectFolderChecks {
	static func run(root: URL, defaults: UserDefaults) async throws {
		let files = FileManager.default
		let project = root.appendingPathComponent("Book", isDirectory: true)
		let chapters = project.appendingPathComponent("Chapters", isDirectory: true)
		let images = project.appendingPathComponent("Images", isDirectory: true)
		let other = root.appendingPathComponent("Book Archive", isDirectory: true)
		for folder in [chapters, images, other] {
			try files.createDirectory(at: folder, withIntermediateDirectories: true)
		}
		let first = chapters.appendingPathComponent("One.md")
		let second = chapters.appendingPathComponent("Two.md")
		let image = images.appendingPathComponent("Café #1.png")
		let outside = other.appendingPathComponent("Private.md")
		let contents = Data("Project contents".utf8)
		for file in [first, second, image, outside] { try contents.write(to: file) }
		try files.createSymbolicLink(at: chapters.appendingPathComponent("Internal"), withDestinationURL: images)
		try files.createSymbolicLink(at: chapters.appendingPathComponent("Escape"), withDestinationURL: other)
		try files.createSymbolicLink(at: chapters.appendingPathComponent("Linked.md"), withDestinationURL: outside)

		let store = DocumentStore(storage: DocumentStorage(root: root.appendingPathComponent("Library")), defaults: defaults)
		let editors = store.editorSessions
		let session = try editors.openExternal(first)
		let folders = AppSettings(defaults: defaults).projectFolders
		try await expectNoAccess(folders, session)
		do {
			try await folders.add(other, containing: first)
			throw CheckFailure()
		} catch ProjectFolder.Failure.unrelated {}
		try verify(folders.folders.isEmpty)
		let nested = try await folders.add(chapters, containing: first)
		try await folders.withResources(for: session) { resolver in
			guard try resolver.resolve("./Two.md#part").lastPathComponent == "Two.md" else { throw CheckFailure() }
			do {
				_ = try resolver.resolve("../Images/Café%20%231.png")
				throw CheckFailure()
			} catch ProjectResourceResolver.Failure.outsideProject {}
		}

		try await folders.add(project)
		try await folders.add(project, containing: second)
		try verify(folders.folders.count == 2)
		let reopened = AppSettings(defaults: defaults).projectFolders
		await reopened.refresh()
		try verify(reopened.folders.count == 2 && reopened.unavailable.isEmpty)
		let sibling = try editors.openExternal(second)
		try await reopened.withResources(for: sibling) { resolver in
			for reference in ["../Images/Café%20%231.png?x=1#fragment", "Internal/Caf%C3%A9 %231.png"] {
				let file = try resolver.resolve(reference)
				guard try Data(contentsOf: file) == contents else { throw CheckFailure() }
			}
			for invalid in ["../../Book Archive/Private.md", "%2e%2e/%2e%2e/Book Archive/Private.md",
							"Escape/Private.md", "Linked.md", outside.path, outside.absoluteString,
							"//host/file", "%2Fetc/passwd", "https://example.org", "Two.md%00",
							"missing.png", "", "#part", "../Images", "Two.md%"] {
				do {
					_ = try resolver.resolve(invalid)
					throw CheckFailure()
				} catch is ProjectResourceResolver.Failure {}
			}
		}
		try await expectNoAccess(reopened, editors.openExternal(outside))
		try await expectNoAccess(reopened, editors.untitled())
		store.create("Library Note", parent: store.root, folder: false)
		guard let file = store.selected, let library = store.open(file) else { throw CheckFailure() }
		let details = store.metadata.details(for: file)
		try await reopened.add(root)
		try await expectNoAccess(reopened, library)
		try verify(store.metadata.details(for: file) == details && store.documents == [file])

		for folder in reopened.folders where folder.id != nested { reopened.remove(folder.id) }
		try verify(reopened.folders.count == 1)
		reopened.remove(nested)
		try await expectNoAccess(reopened, session)
		try verify(AppSettings(defaults: defaults).projectFolders.folders.isEmpty)
		// An unreadable bookmark must not grant access just because the saved path matches.
		let key = "projectFolderBookmarks"
		// Recreate the old on-disk shape with a real read-only bookmark.
		let legacy = try ProjectFolder(chapters, writable: false)
		let data = try PropertyListEncoder().encode([legacy])
		guard var entries = try PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else {
			throw CheckFailure()
		}
		entries[0].removeValue(forKey: "writeAccess")
		defaults.set(try PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0), forKey: key)
		let migrated = ProjectFolderStore(defaults: defaults)
		await migrated.refresh()
		try verify(migrated.folders.first?.allowsWriting == false && migrated.writeAccess(for: first) == nil)
		try verify(try migrated.folders.first?.access().current.allowsWriting == false)
		let parent = try await migrated.add(project)
		try verify(migrated.writeAccess(for: first)?.current.id == parent)
		try verify(migrated.writeAccess(for: outside) == nil)
		try verify(migrated.writeAccess(for: chapters.appendingPathComponent("Linked.md")) == nil)
		migrated.remove(parent)
		try verify(migrated.writeAccess(for: first) == nil)
		try await migrated.add(chapters)
		let upgraded = ProjectFolderStore(defaults: defaults)
		try verify(upgraded.folders.count == 1 && upgraded.writeAccess(for: first) != nil)
		for name in ["Documents", "Desktop", "Downloads"] {
			let directory = URL(fileURLWithPath: "/Users/Writer/\(name)", isDirectory: true)
			let file = directory.appendingPathComponent("Book/Chapters/File.md", isDirectory: false)
			try verify(ProjectFolderStore.suggestedParent(for: file) == directory)
		}
		try verify(ProjectFolderStore.suggestedParent(for: first) == nil)
		print("Read-only bookmark compatibility, explicit upgrades, permission removal and parent suggestions passed")
		let invalid = [["id": nested.uuidString, "path": chapters.standardizedFileURL.path, "bookmark": Data()] as [String: Any]]
		defaults.set(try PropertyListSerialization.data(fromPropertyList: invalid, format: .binary, options: 0), forKey: key)
		let damaged = ProjectFolderStore(defaults: defaults)
		await damaged.refresh()
		try verify(damaged.unavailable == [nested])
		do {
			_ = try await damaged.withResources(for: session) { _ in true }
			throw CheckFailure()
		} catch ProjectFolder.Failure.unavailable {}
		let renewed = try await damaged.add(chapters, containing: first)
		try verify(damaged.unavailable.isEmpty && damaged.folders.count == 1)
		let name = try await damaged.withResources(for: session) { try $0.resolve("Two.md").lastPathComponent }
		try verify(name == "Two.md")
		damaged.remove(renewed)
		try verify(try Data(contentsOf: first) == contents)
		try verify(try Data(contentsOf: image) == contents)
		print("Project bookmarks, folder boundaries, shared access, Unicode paths, links, removal and Library isolation passed")
	}

	private static func expectNoAccess(_ folders: ProjectFolderStore, _ session: EditorSession) async throws {
		do {
			try await folders.withResources(for: session) { _ in throw CheckFailure() }
			throw CheckFailure()
		} catch ProjectFolder.Failure.noFolder {}
	}
}
