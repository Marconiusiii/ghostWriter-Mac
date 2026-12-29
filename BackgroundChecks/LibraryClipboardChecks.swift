import AppKit

enum LibraryClipboardChecks {
	@MainActor static func run(root: URL, defaults: UserDefaults) throws {
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let book = try storage.create("Book", in: storage.root, folder: true)
		let part = try storage.create("Part", in: book, folder: true)
		let child = try storage.create("First", in: part, folder: false)
		let destination = try storage.create("Travel", in: storage.root, folder: true)
		let files = try (1...4).map { try storage.create("Draft \($0)", in: book, folder: false) }
		let board = NSPasteboard.withUniqueName()
		defer { board.releaseGlobally() }
		let clipboard = LibraryClipboard(board: board)
		let store = DocumentStore(storage: storage, defaults: defaults)
		store.navigate(.folder(book))
		store.sort.field = .manual
		store.listExpansion.insert(part)
		store.setSelection([child, part, files[0]])
		try verify(store.selected == nil && store.selectedDocument == nil)
		try verify(store.orderedItems(store.selection) == [files[0], part])
		try verify(!store.transfer([part], operation: .move(part)))
		store.failure = nil
		let group = Array(files[1...2])
		store.setSelection(Set(group))
		store.moveSelection(group, step: .up)
		try verify(store.visible == group + [files[0], files[3], part])
		store.moveSelection(group, step: .bottom)
		try verify(store.visible == [files[0], files[3], part] + group && store.selection == Set(group))
		store.moveSelection(group, step: .top)
		try verify(store.visible.prefix(2).elementsEqual(group))
		guard let editor = store.open(files[1]) else { throw CheckFailure() }
		editor.buffer.text = "A saved draft"
		editor.buffer.dirty = true
		editor.buffer.selection = NSRange(location: 3, length: 0)
		clipboard.copy(group, from: store)
		try verify(clipboard.hasFiles)
		let urls = board.readObjects(forClasses: [NSURL.self]) as? [URL]
		try verify(urls == group)
		store.navigate(.folder(destination))
		try verify(clipboard.paste(into: destination, in: store, moving: false))
		let copies = group.map { destination.appendingPathComponent($0.lastPathComponent) }
		try verify(store.selection == Set(copies) && editor.url == files[1])
		try verify(try String(contentsOf: copies[0], encoding: .utf8) == "A saved draft")
		try verify(store.transfer([copies[0]], operation: .trash))
		try verify(!clipboard.paste(into: destination, in: store, moving: true))
		try verify(!FileManager.default.fileExists(atPath: copies[0].path) && store.documents.contains(files[1]))
		store.failure = nil
		try verify(store.transfer([copies[1]], operation: .trash))
		try verify(clipboard.paste(into: destination, in: store, moving: true))
		try verify(editor.url == copies[0] && editor.buffer.selection.location == 3)
		try verify(store.selection == Set(copies) && !store.documents.contains(files[1]))
		store.finish(editor)
		try verify(store.transfer(copies, operation: .duplicate))
		try verify(store.selection.count == 2 && store.selection.isDisjoint(with: copies))
		try verify(store.transfer(Array(store.selection), operation: .trash))
		try verify(store.deleted.count == 4)
		clipboard.copy([part, child], from: store)
		try verify(clipboard.paste(into: destination, in: store, moving: false))
		try verify(store.selected == destination.appendingPathComponent("Part", isDirectory: true))
		let external = root.deletingLastPathComponent().appendingPathComponent("Finder.md")
		try Data("Finder text".utf8).write(to: external, options: .withoutOverwriting)
		board.clearContents()
		try verify(board.writeObjects([external as NSURL]))
		try verify(!clipboard.paste(into: destination, in: store, moving: true))
		store.failure = nil
		try verify(clipboard.paste(into: destination, in: store, moving: false))
		try verify(try Data(contentsOf: external) == Data(contentsOf: destination.appendingPathComponent("Finder.md")))

		var messages = [String]()
		store.announceMovement = { messages.append($0) }
		store.navigate(.folder(book))
		let drag = store.documentDrag
		store.sort.field = .name
		store.setSelection([files[0], files[3]])
		drag.hold(files[0], in: store)
		store.select(part)
		try verify(drag.movementLabel(for: part, order: nil, in: store) == "Moved into Part.")
		drag.navigate(to: part, in: store)
		try verify(drag.indicator == .folder(part))
		drag.release(files[0])
		try verify(messages == ["Moved into Part."] && store.selection.count == 2)
		try verify(store.directory == part)
		store.navigate(.folder(storage.root))
		store.sort.field = .manual
		drag.hold(book, in: store)
		let order = drag.navigationOrder(in: store)
		try verify(drag.movementLabel(for: destination, order: order, in: store) == "Moved into Travel.")
		drag.navigate(to: destination, in: store, spokenByRow: true)
		_ = drag.begin(book, in: store, voiceOver: true)
		drag.release(book)
		try verify(drag.rowTarget(book, y: 12, height: 24) == .folder(destination))
		try verify(drag.drop(.folder(destination)))
		try verify(store.directories.contains(destination.appendingPathComponent("Book", isDirectory: true)))
		// The folder row already provided the second movement confirmation.
		try verify(messages == ["Moved into Part."])
		messages.removeAll()
		clipboard.copy([copies[0]], from: store)
		try verify(messages == ["Copied \(copies[0].lastPathComponent)."])
		try verify(clipboard.paste(into: destination, in: store, moving: false))
		try verify(messages.last == "Pasted item." && messages.count == 2)
		try verify(store.transfer([copies[0]], operation: .duplicate))
		try verify(messages.last == "Duplicated \(copies[0].lastPathComponent)." && messages.count == 3)
		var completions = 0
		store.transferCompleted = { completions += 1 }
		store.navigate(.folder(storage.root))
		for mode in [LibraryPresentation.list, .columns] {
			store.setPresentation(mode)
			let column = store.showsColumns ? storage.root : nil
			let source = try storage.create("Source \(mode)", in: storage.root, folder: false)
			let second = try storage.create("Second \(mode)", in: storage.root, folder: false)
			try store.reload()
			let before = completions
			messages.removeAll()
			store.setSelection([source, second])
			clipboard.copy([source, second], from: store)
			// VoiceOver can be on the destination while selection remains on the sources.
			try verify(clipboard.paste(in: store, moving: false, focusedRow: destination, column: column))
			try verify(store.directory == storage.root && completions == before + 1)
			try verify(messages == ["Copied 2 items.", "Pasted 2 items."])
			let targets = [source, second].map { destination.appendingPathComponent($0.lastPathComponent) }
			try verify(targets.allSatisfy(store.containsItem) && store.containsItem(source))
			store.select(destination)
			try verify(!clipboard.paste(in: store, moving: true, focusedRow: nil, column: column))
			try verify(completions == before + 1 && store.selected == destination)
			store.failure = nil
			try verify(store.transfer(targets, operation: .trash))
			try verify(messages.last == "Moved 2 items to Trash.")
			messages.removeLast()
			store.select(destination)
			try verify(clipboard.paste(in: store, moving: true, focusedRow: nil, column: column))
			try verify(store.selected == destination && store.directory == storage.root)
			try verify(targets.allSatisfy(store.containsItem) && !store.containsItem(source) && !store.containsItem(second))
			try verify(completions == before + 2 && messages == ["Copied 2 items.", "Pasted 2 items.", "Moved 2 items into Travel."])
			clipboard.copy(targets, from: store)
			try verify(!clipboard.paste(in: store, moving: true, focusedRow: destination, column: column))
			try verify(completions == before + 2 && messages.count == 4)
			store.activateItem(destination)
			try verify(clipboard.paste(in: store, moving: false, focusedRow: nil, column: store.showsColumns ? destination : nil))
			try verify(store.directory == destination && store.selection.count == 2 && completions == before + 3)
			store.navigate(.folder(storage.root))
		}
		print("Multiple selection, file clipboard, batch conflicts, folder drops and editor continuity passed")
	}
}
