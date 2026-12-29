import AppKit

enum LibraryUndoChecks {
	@MainActor static func run(root: URL) async throws {
		let suite = "Undo-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let folder = try storage.create("Book", in: storage.root, folder: true)
		let chapter = try storage.create("Chapter", in: folder, folder: true)
		let files = try ["A", "B", "C"].map { try storage.create($0, in: folder, folder: false) }
		let first = files[0]
		let second = files[1]
		let images = folder.appendingPathComponent("A-images", isDirectory: true)
		try FileManager.default.createDirectory(at: images, withIntermediateDirectories: false)
		let image = Data("test".utf8)
		try image.write(to: images.appendingPathComponent("moon.svg"))
		try DocumentAssetNaming.record(["moon.svg"]).write(to: images.appendingPathComponent(DocumentAssetNaming.marker))
		let markdown = "![Moon](A-images/moon.svg)"
		try Data(markdown.utf8).write(to: first)
		let store = DocumentStore(storage: storage, defaults: defaults)
		let manager = UndoManager()
		manager.groupsByEvent = false
		store.libraryUndoManager = manager
		var messages = [String]()
		store.completedAnnouncement = { messages.append($0) }
		store.navigate(.folder(folder))
		store.sort.field = .manual
		store.metadata.toggleInclusion(first)
		let initial = store.visible
		store.moveSelection([first, second], step: .bottom)
		let sorted = store.visible
		try verify(initial != sorted && manager.undoActionName == "Move")
		func shortcut(_ flags: NSEvent.ModifierFlags) -> Bool {
			guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
				timestamp: 0, windowNumber: 0, context: nil, characters: "z", charactersIgnoringModifiers: "z",
				isARepeat: false, keyCode: 6) else { return false }
			return store.handleLibraryUndo(event)
		}
		store.navigate(.all)
		try verify(!shortcut([.command, .option]) && manager.canUndo)
		try verify(shortcut(.command))
		store.navigate(.folder(folder))
		try verify(store.visible == initial && messages.last == "Move undone.")
		try verify(shortcut([.command, .shift]))
		try verify(store.visible == sorted && messages.last == "Move redone.")
		manager.undo()

		let board = NSPasteboard.withUniqueName()
		defer { board.releaseGlobally() }
		let clipboard = LibraryClipboard(board: board)
		clipboard.copy([first, second], from: store)
		try verify(!manager.canUndo && manager.canRedo)
		try verify(clipboard.paste(into: chapter, in: store, moving: false))
		let copied = chapter.appendingPathComponent("A.md")
		let copiedSecond = chapter.appendingPathComponent("B.md")
		try verify(manager.undoActionName == "Paste" && !manager.canRedo)
		board.clearContents()
		guard let edited = store.open(copiedSecond) else { throw CheckFailure() }
		edited.buffer.text = "Edited later"
		edited.buffer.dirty = true
		messages.removeAll()
		for _ in 0..<2 {
			manager.undo()
			try verify(store.deleted.count == 2 && store.children(in: chapter).isEmpty && !manager.canUndo)
			try verify(store.containsItem(first) && store.containsItem(second))
			manager.redo()
			try verify(store.deleted.isEmpty && store.containsItem(copied) && store.containsItem(copiedSecond))
			try verify(try String(contentsOf: copiedSecond, encoding: .utf8) == "Edited later")
			try verify(try String(contentsOf: copied, encoding: .utf8) == markdown)
			try verify(try Data(contentsOf: chapter.appendingPathComponent("A-images/moon.svg")) == image)
		}
		try verify(messages == ["Paste undone.", "Paste redone.", "Paste undone.", "Paste redone."])
		manager.undo()
		try verify(!store.transfer([folder], operation: .move(chapter)) && manager.canRedo)
		store.failure = nil
		store.navigate(.folder(folder))
		store.setPresentation(.columns)
		store.duplicate(chapter)
		let duplicate = folder.appendingPathComponent("Chapter copy", isDirectory: true)
		try verify(store.containsItem(duplicate))
		try verify(manager.undoActionName == "Duplicate" && !manager.canRedo)
		manager.undo()
		try verify(!store.containsItem(duplicate))
		manager.redo()
		try verify(store.containsItem(duplicate))
		manager.undo()

		guard let editor = store.open(first) else { throw CheckFailure() }
		editor.buffer.selection = NSRange(location: 3, length: 0)
		let moved = chapter.appendingPathComponent("A.md")
		store.metadata.setSort(DocumentSort(field: .manual), for: chapter)
		messages.removeAll()
		store.sheet = .move([first])
		try verify(!shortcut(.command))
		try verify(store.moveItem(first, into: chapter, position: 1))
		try verify(messages.isEmpty)
		store.sheetDismissed()
		try verify(messages == ["Moved into Chapter."])
		let afterMove = store.metadata.sort(for: chapter).manualOrder
		try verify(!afterMove.isEmpty && editor.url == moved)
		manager.undo()
		try verify(store.metadata.sort(for: chapter).manualOrder.isEmpty && editor.url == first)
		try verify(editor.buffer.selection.location == 3 && !store.metadata.details(for: first).included)
		try verify(try Data(contentsOf: images.appendingPathComponent("moon.svg")) == image)
		manager.redo()
		try verify(editor.url == moved && store.metadata.sort(for: chapter).manualOrder == afterMove)
		manager.undo()
		store.finish(editor)

		messages.removeAll()
		store.sheet = .rename(folder)
		guard let renamed = store.relocate(folder, parent: storage.root, name: "Novel") else { throw CheckFailure() }
		try verify(messages.isEmpty)
		store.sheetDismissed()
		try verify(manager.undoActionName == "Rename" && messages == ["Renamed to Novel."])
		manager.undo()
		try verify(store.containsItem(first) && store.containsItem(chapter))
		manager.redo()
		try verify(store.containsItem(renamed))
		manager.undo()
		store.discard(first)
		guard let deleted = store.deleted.first(where: { storage.originalLocation(of: $0) == first }) else { throw CheckFailure() }
		try verify(manager.undoActionName == "Move to Trash")
		manager.undo()
		try verify(store.containsItem(first) && !store.deleted.contains(deleted))
		manager.redo()
		try verify(store.deleted.contains(deleted))
		store.restore(deleted)
		try verify(manager.undoActionName == "Restore" && store.containsItem(first))
		manager.undo()
		try verify(store.deleted.contains(deleted) && storage.originalLocation(of: deleted) == first)
		manager.redo()
		try verify(store.containsItem(first))

		// A canceled drag must leave the last action intact. A committed drop
		// and the reverse of that drop each register exactly one group.
		store.navigate(.folder(folder))
		store.select(second)
		let drag = store.documentDrag
		_ = drag.begin(second, in: store)
		drag.cancel()
		try verify(manager.undoActionName == "Restore")
		_ = drag.begin(second, in: store)
		try verify(drag.drop(.folder(chapter)))
		try verify(manager.undoActionName == "Move" && store.containsItem(copiedSecond))
		manager.undo()
		try verify(manager.undoActionName == "Restore" && store.containsItem(second))
		manager.redo()
		try verify(store.containsItem(copiedSecond))
		manager.undo()
		try verify(store.containsItem(second))

		// Validate the entire batch before reversing any move.
		try verify(store.transfer([first, second], operation: .move(chapter)))
		let conflict = try storage.create("B", in: folder, folder: false)
		try Data("Do not replace".utf8).write(to: conflict)
		messages.removeAll()
		manager.undo()
		try verify(store.failure != nil && messages.isEmpty && store.containsItem(moved) && store.containsItem(copiedSecond))
		try verify(try String(contentsOf: conflict, encoding: .utf8) == "Do not replace")
		store.failure = nil
		try store.reload()
		try verify(store.transfer([moved], operation: .move(folder)))
		try verify(manager.canUndo)
		try await store.changeRoot(to: DocumentStorage(root: root.appendingPathComponent("Other")), copy: false)
		try verify(!manager.canUndo && !manager.canRedo)
		print("Library undo and redo, groups, edited copies, companion images, collisions and history isolation passed")
	}
}
