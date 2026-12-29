import Foundation

enum DocumentMigrationChecks {
	@MainActor static func run(root: URL, defaults: UserDefaults) async throws {
		try await checkCloudSnapshots(root.appendingPathComponent(".snapshots"), defaults: defaults)
		let local = DocumentStorage(root: root.appendingPathComponent("Local", isDirectory: true))
		let remote = DocumentStorage(root: root.appendingPathComponent("Remote", isDirectory: true), cloud: true)
		let store = DocumentStore(storage: local, defaults: defaults)
		try verify(!store.storage.cloud)
		store.create("Field journal", parent: store.root, folder: true)
		let directory = store.directory
		store.create("Winter", parent: directory, folder: false)
		let winter = store.selected!
		let session = store.open(winter)!
		let source = "Snowmelt by the footbridge.\n\n![Ice crystals](.ghostwriter-assets-test/frost.png)"
		session.buffer.text = source
		session.buffer.dirty = true
		session.buffer.selection = NSRange(location: 9, length: 0)
		let assets = directory.appendingPathComponent(".ghostwriter-assets-test", isDirectory: true)
		let files = FileManager.default
		try files.createDirectory(at: assets, withIntermediateDirectories: false)
		let imageData = Data([137, 80, 78, 71])
		try imageData.write(to: assets.appendingPathComponent("frost.png"))
		let trash = local.trash.appendingPathComponent("Discarded.md")
		try Data("First draft".utf8).write(to: trash)
		try remote.prepare()
		let localStyles = try WordStylesheetLoader.prepare(in: local.root)
		let remoteStyles = try WordStylesheetLoader.prepare(in: remote.root)
		let style = Data(WordStylesheetLoader.largePrint.utf8)
		try style.write(to: localStyles.appendingPathComponent("Draft.json"))
		let existing = Data(#"{"version":1}"#.utf8)
		try existing.write(to: remoteStyles.appendingPathComponent("Draft.json"))
		let other = try remote.create("Winter", in: remote.root, folder: false)
		try Data("Existing manuscript".utf8).write(to: other)
		session.sheet = .rename
		do {
			try await store.changeRoot(to: remote, copy: true)
			throw CheckFailure()
		} catch DocumentAvailability.busy {}
		try verify(!session.closed && !store.storage.cloud)
		session.sheet = nil

		let manager = store.editorSessions
		let first = root.appendingPathComponent("Winter.md")
		let folder = root.appendingPathComponent("Outside", isDirectory: true)
		try files.createDirectory(at: folder, withIntermediateDirectories: true)
		let second = folder.appendingPathComponent("Winter.md")
		for file in [first, second] { try Data("External text".utf8).write(to: file) }
		let external = try manager.openExternal(first)
		let another = try manager.openExternal(second)
		let duplicate = try manager.openExternal(first)
		try verify(duplicate === external && another !== external && store.sessions.count == 1)
		external.buffer.selection = NSRange(location: 2, length: 0)
		another.buffer.selection = NSRange(location: 5, length: 0)
		try verify(external.save() && another.save())
		manager.finish(external)
		manager.finish(another)
		let writer = try manager.openExternal(first)
		let reader = try manager.openExternal(second)
		try verify(writer.buffer.position == 2 && reader.buffer.position == 5)
		writer.buffer.text = "Pending outside edit"
		writer.buffer.dirty = true
		writer.changed()
		let draft = try manager.untitled(text: "Unsaved text")
		let blank = try manager.untitled()
		try verify(draft !== blank && draft.url == nil && !draft.save() && draft.buffer.dirty)
		draft.sheet = .outline
		try verify(!session.closed && store.session(for: first) == nil)
		try await store.changeRoot(to: remote, copy: true)
		try verify(!writer.closed && !reader.closed && !draft.closed && !blank.closed)
		try verify(writer.buffer.dirty && draft.buffer.text == "Unsaved text")
		try verify(try String(contentsOf: first, encoding: .utf8) == "External text")
		try verify(!store.saveAll() && draft.buffer.dirty && writer.buffer.dirty)
		try verify(writer.save())
		try verify(!store.saveAll() && draft.buffer.dirty)
		try verify(try String(contentsOf: first, encoding: .utf8) == "Pending outside edit")
		for editor in [writer, reader, draft, blank] { manager.finish(editor) }
		print("Independent external cursors, duplicate opens, draft protection and Library isolation passed")
		try verify(store.storage.cloud && session.closed && store.documents.count == 2)
		try verify(try Data(contentsOf: remoteStyles.appendingPathComponent("Draft.json")) == existing)
		try verify(try Data(contentsOf: remoteStyles.appendingPathComponent("Draft 2.json")) == style)
		try verify(!store.directories.contains(remoteStyles))
		let copy = remote.root.appendingPathComponent("From My Mac/Field journal/Winter.md")
		let originalData = try Data(contentsOf: winter)
		let copyData = try Data(contentsOf: copy)
		let unchanged = try String(contentsOf: other, encoding: .utf8)
		try verify(unchanged == "Existing manuscript" && originalData == copyData && copyData == Data(source.utf8))
		let copiedAsset = copy.deletingLastPathComponent().appendingPathComponent(".ghostwriter-assets-test/frost.png")
		let actual = try Data(contentsOf: copiedAsset)
		try verify(actual == imageData && store.deleted.isEmpty && files.fileExists(atPath: trash.path))
		try verify(store.open(copy)?.buffer.position == 9)
		try await store.changeRoot(to: local, copy: false)
		try verify(store.open(winter)?.buffer.position == 9 && store.documents.count == 1)
		try await store.changeRoot(to: remote, copy: true)
		try verify(store.documents.contains { $0.path.contains("From My Mac 2/") })
		do {
			_ = try DocumentMigration(source: root, destination: remote.root, folderName: "Nested").copy()
			throw CheckFailure()
		} catch DocumentMigration.Failure.overlapping {}
		let link = local.root.appendingPathComponent("Alias.md")
		try files.createSymbolicLink(at: link, withDestinationURL: other)
		do {
			_ = try DocumentMigration(source: local.root, destination: remote.root, folderName: "Linked").copy()
			throw CheckFailure()
		} catch DocumentMigration.Failure.invalid {}
		let remaining = try files.contentsOfDirectory(atPath: remote.root.path)
		try verify(!remaining.contains { $0.hasPrefix(".ghostwriter-import-") })
		let cloudSession = store.open(other)!
		let update = "An edit from the tablet."
		try update.write(to: other, atomically: true, encoding: .utf8)
		cloudSession.checkForExternalChanges()
		for _ in 0..<100 where cloudSession.failure == nil {
			try await Task.sleep(for: .milliseconds(20))
		}
		try verify(cloudSession.failure != nil && cloudSession.buffer.text == unchanged)
		cloudSession.failure = nil
		let sky = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="12" height="12"/>"#.utf8)
		let skyFolder = remote.root.appendingPathComponent("Winter-images", isDirectory: true)
		try files.createDirectory(at: skyFolder, withIntermediateDirectories: false)
		try sky.write(to: skyFolder.appendingPathComponent("sky.svg"))
		try DocumentAssetNaming.record(["sky.svg"]).write(to: skyFolder.appendingPathComponent(DocumentAssetNaming.marker))
		cloudSession.buffer.text = "Unsent changes after disconnect\n\n![Sky](Winter-images/sky.svg)"
		cloudSession.buffer.dirty = true
		cloudSession.cloudDisconnected = true
		try verify(!cloudSession.save())
		store.saveCopy(cloudSession)
		let recovery = try String(contentsOf: cloudSession.url!, encoding: .utf8)
		let untouched = try String(contentsOf: other, encoding: .utf8)
		try verify(cloudSession.closed && cloudSession.url?.deletingLastPathComponent().path == local.root.path)
		try verify(recovery == "Unsent changes after disconnect\n\n![Sky](Winter-copy-images/sky.svg)" && untouched == update)
		try verify(try Data(contentsOf: local.root.appendingPathComponent("Winter-copy-images/sky.svg")) == sky)
		print("External edit detection and disconnected local recovery passed")
		print("Isolated Library switching, copy verification, cursor migration, migration collisions and link rejection passed")
	}

	@MainActor private static func checkCloudSnapshots(_ root: URL, defaults: UserDefaults) async throws {
		let storage = DocumentStorage(root: root, cloud: true)
		try storage.prepare()
		let file = try storage.create("Story", in: storage.root, folder: false)
		let store = DocumentStore(storage: storage, defaults: defaults)
		try verify(store.location == .folder(storage.root))
		store.navigate(.all)
		var snapshot = [file: Document.readMetadata(file)]
		try store.applyCloudSnapshot(snapshot, structureChanged: true)
		store.select(file)
		store.search = "Story"
		await store.waitForSearch()
		try verify(store.visible == [file])
		// A folder outside the snapshot is picked up only on a structural refresh.
		let folder = try storage.create("New", in: storage.root, folder: true)
		snapshot[file]?.sync = .uploading(percent: 50)
		try store.applyCloudSnapshot(snapshot, structureChanged: false)
		try verify(!store.searching && store.selected == file && store.visible == [file])
		try verify(store.document(for: file).sync == .uploading(percent: 50) && !store.directories.contains(folder))
		try store.applyCloudSnapshot(snapshot, structureChanged: true)
		await store.waitForSearch()
		try verify(store.directories.contains(folder))
		store.search = "midnight"
		await store.waitForSearch()
		try verify(store.visible.isEmpty)
		try Data("midnight".utf8).write(to: file)
		snapshot[file] = Document.readMetadata(URL(fileURLWithPath: file.path))
		try store.applyCloudSnapshot(snapshot, structureChanged: false)
		await store.waitForSearch()
		try verify(store.visible == [file])
		store.search = ""
		let renamed = try storage.relocate(file, to: folder, name: "Revised")
		try store.applyCloudSnapshot([renamed: Document.readMetadata(renamed)], structureChanged: false)
		try verify(store.visible == [renamed])
		let remote = folder.appendingPathComponent("Unloaded.txt")
		var next = [renamed: Document.readMetadata(renamed), remote: Document(url: remote, remoteOnly: true)]
		try store.applyCloudSnapshot(next, structureChanged: false)
		try verify(store.remoteOnly == [remote] && store.visible.contains(remote))
		try Data("Local".utf8).write(to: remote)
		next[remote] = Document.readMetadata(remote)
		try store.applyCloudSnapshot(next, structureChanged: false)
		try verify(store.remoteOnly.isEmpty && store.document(for: remote).byteCount == 5)
		print("Status-only snapshots, structural reload, content search, rename and download passed")
	}
}
