import Foundation

enum LibraryRecentsChecks {
	@MainActor static func run(root: URL) async throws {
		let suite = "Recents-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let storage = DocumentStorage(root: root.appendingPathComponent("Local", isDirectory: true))
		try storage.prepare()
		let folder = try storage.create("Notes", in: storage.root, folder: true)
		let empty = try storage.create("Empty", in: folder, folder: true)
		let files = try (0..<13).map { index in
			let url = try storage.create("Entry \(index)", in: index.isMultiple(of: 2) ? folder : storage.root, folder: false)
			let date = Date(timeIntervalSince1970: Double(1_700_000_000 + index * 60))
			try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
			return url
		}
		let store = DocumentStore(storage: storage, defaults: defaults)
		let settings = AppSettings(defaults: defaults)
		try verify(settings.sidebarItems == Set(LibrarySidebarItem.allCases))
		try verify(store.location == .folder(storage.root) && store.presentation == .list)
		try verify(store.disclosureState(for: folder) == false && store.disclosureState(for: empty) == nil)
		store.listExpansion.insert(folder)
		try verify(store.disclosureState(for: folder) == true)
		store.search = "Notes"
		try verify(store.disclosureState(for: folder) == nil)
		store.search = ""
		store.setPresentation(.columns)
		try verify(store.disclosureState(for: folder) == nil)
		store.navigate(.recents)
		let expected = Array(files.reversed().prefix(10))
		try verify(!store.showsColumns && store.visible == expected && store.count(showing: 10).total == 10)
		store.metadata.togglePin(files[4])
		try verify(!store.canReorder(files[4]) && store.visible == expected)
		store.search = "Entry 0"
		await store.waitForSearch()
		try verify(store.visible.isEmpty && store.count(showing: 0).total == 10)
		store.search = ""
		guard let editor = store.open(files[0]) else { throw CheckFailure() }
		try verify(store.visible == expected && editor.url == files[0])
		store.select(files[3])
		editor.buffer.text = "A new entry"
		editor.buffer.dirty = true
		try verify(editor.save())
		let edited = [files[0]] + expected.dropLast()
		try verify(store.visible == edited && store.selection.isEmpty)
		store.finish(editor)
		let reopened = DocumentStore(storage: storage, defaults: defaults)
		try verify(reopened.location == .folder(storage.root) && reopened.showsColumns)
		reopened.navigate(.recents)
		try verify(reopened.visible == edited && !reopened.showsColumns)
		let history = UndoManager()
		history.groupsByEvent = false
		reopened.libraryUndoManager = history
		let original = files[0]
		guard let renamed = reopened.relocate(original, parent: folder, name: "Revision") else { throw CheckFailure() }
		reopened.navigate(.recents)
		try verify(reopened.visible.first == renamed && !reopened.visible.contains(original))
		try verify(reopened.moveItem(renamed, into: storage.root))
		let moved = storage.root.appendingPathComponent("Revision.md")
		reopened.navigate(.recents)
		try verify(reopened.visible.first == moved && !reopened.visible.contains(renamed))
		reopened.discard(moved)
		try verify(reopened.visible == expected && reopened.deleted.count == 1)
		try verify(reopened.deleted[0].deletingLastPathComponent().lastPathComponent == "Recently Deleted")
		history.undo()
		try verify(reopened.visible.first == moved && reopened.deleted.isEmpty)
		history.redo()
		reopened.restore(reopened.deleted[0])
		reopened.navigate(.recents)
		try verify(reopened.visible.first == moved && reopened.visible.count == 10)
		for (item, location) in [(LibrarySidebarItem.recents, Location.recents), (.allDocuments, .all), (.folders, .folder(folder))] {
			reopened.navigate(location)
			reopened.setSidebarItem(item, visible: false, settings: settings)
			try verify(reopened.location == .folder(storage.root) && reopened.showsColumns)
		}
		try verify(AppSettings(defaults: defaults).sidebarItems.isEmpty)
		reopened.activateItem(folder)
		try verify(reopened.directory == folder && reopened.sidebarLocation(showing: settings.sidebarItems) == nil)
		reopened.navigate(.deleted)
		try verify(reopened.sidebarLocation(showing: settings.sidebarItems) == .deleted)
		reopened.setSidebarItem(.recents, visible: true, settings: settings)
		try verify(AppSettings(defaults: defaults).sidebarItems == [.recents])
		let remote = DocumentStorage(root: root.appendingPathComponent("Cloud", isDirectory: true), cloud: true)
		try await reopened.changeRoot(to: remote, copy: false)
		try verify(reopened.location == .folder(remote.root) && reopened.showsColumns)
		reopened.navigate(.recents)
		try verify(reopened.visible.isEmpty)
		let cloud = remote.root.appendingPathComponent("Remote.md")
		let other = remote.root.appendingPathComponent("Other.md")
		var snapshot = [cloud: Document(url: cloud, modified: Date(timeIntervalSince1970: 123), remoteOnly: true),
						other: Document(url: other, modified: Date(timeIntervalSince1970: 456), remoteOnly: true)]
		try reopened.applyCloudSnapshot(snapshot, structureChanged: true)
		try verify(reopened.visible == [other, cloud])
		snapshot[cloud]?.modified = Date(timeIntervalSince1970: 789)
		try reopened.applyCloudSnapshot(snapshot, structureChanged: false)
		try verify(reopened.visible == [cloud, other])
		try await reopened.changeRoot(to: storage, copy: false)
		try verify(reopened.location == .folder(storage.root) && reopened.showsColumns)
		reopened.setPresentation(.list)
		let local = DocumentStore(storage: storage, defaults: defaults)
		try verify(local.presentation == .list && local.location == .folder(storage.root))
		local.navigate(.recents)
		try verify(local.visible.first == moved && !local.visible.contains(cloud))
		print("Recents, saves, relaunch, disclosure states, sidebar options, Deleted and storage isolation passed")
	}
}
