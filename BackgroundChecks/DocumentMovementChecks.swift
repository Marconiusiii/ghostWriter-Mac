import Foundation

enum DocumentMovementChecks {
	@MainActor static func run(root: URL) throws {
		let suite = "Movement-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		try LibraryColumnChecks.run(root: root.appendingPathComponent("Columns", isDirectory: true))
		try LibraryClipboardChecks.run(root: root.appendingPathComponent("Clipboard", isDirectory: true), defaults: defaults)
		let storage = DocumentStorage(root: root.appendingPathComponent("Travel Essays", isDirectory: true))
		try storage.prepare()
		let files = try (1...5).map { try storage.create("Chapter \($0)", in: storage.root, folder: false) }
		let first = files[0], second = files[1], third = files[2], fourth = files[3], last = files[4]
		let text = "# Kyoto\n\nA bell rings through the rain."
		try text.write(to: last, atomically: true, encoding: .utf8)
		let store = DocumentStore(storage: storage, defaults: defaults)
		var messages: [String] = []
		store.announceMovement = { messages.append($0) }
		store.navigate(.folder(storage.root))
		store.sort.field = .manual
		var opened: [URL] = []
		store.presentEditor = { session, _ in
			if let url = session.libraryURL { opened.append(url) }
		}
		func openSelection(_ row: URL?) {
			store.openItems(store.orderedItems(store.openTargets(focusedRow: row)))
		}
		store.select(nil)
		try verify(store.openTargets(focusedRow: nil).isEmpty)
		openSelection(second)
		store.setSelection([first, third])
		openSelection(second)
		try verify(opened == [second, second] && store.sessions.count == 1)
		openSelection(first)
		try verify(opened == [second, second, first, third] && store.sessions.count == 3)
		store.sheet = .rename(first)
		try verify(store.openTargets(focusedRow: second).isEmpty)
		store.sheet = nil
		store.presentEditor = nil
		for session in store.sessions { store.finish(session) }
		store.select(last)
		let drag = store.documentDrag
		try checkHeldNavigation(store, files: files)
		messages = []
		drag.hold(fourth)
		for file in [third, second, third] {
			store.select(file)
			drag.navigate(to: file, in: store)
			// Cursor tracking can report the same row as the selection.
			drag.navigate(to: file, in: store)
			try verify(store.visible == files)
		}
		drag.release(fourth)
		try verify(messages == ["Moved above Chapter 3.", "Moved above Chapter 2.", "Moved below Chapter 2."])
		try verify(store.visible == [first, second, fourth, third, last] && store.selected == fourth)
		messages = []
		store.move(fourth, step: .down)
		store.move(fourth, step: .up)
		store.move(fourth, step: .down)
		try verify(messages == ["Moved below Chapter 3.", "Moved above Chapter 3.", "Moved below Chapter 3."])
		try verify(store.visible == files)
		messages = []
		store.select(last)
		_ = drag.begin(last, in: store)
		for file in [fourth, third, second, first] {
			try verify(drag.hover(.row(file, below: false)))
			try verify(drag.hover(.row(file, below: false)))
		}
		try verify(messages == ["Moving Chapter 5.", "Moved above Chapter 4.", "Moved above Chapter 3.",
								"Moved above Chapter 2.", "Moved to Top."], messages.description)
		try verify(store.visible == files)
		try verify(drag.drop(.row(first, below: false)) && messages.last == "Moved to Top.")
		try verify(store.visible == [last, first, second, third, fourth] && store.selected == last)
		messages = []
		_ = drag.begin(last, in: store)
		for file in [first, second, third, fourth] { drag.hover(.row(file, below: true)) }
		try verify(messages == ["Moving Chapter 5.", "Moved below Chapter 1.", "Moved below Chapter 2.",
								"Moved below Chapter 3.", "Moved to Bottom."])
		drag.cancel()
		try verify(messages.last == "Move canceled." && store.visible.first == last)
		store.move(last, step: .down)
		try verify(messages.last == "Moved below Chapter 1.")
		store.move(last, step: .up)
		try verify(messages.last == "Moved above Chapter 1.")
		store.move(last, step: .bottom)
		try verify(store.visible == files && messages.last == "Moved to Bottom.")

		_ = drag.begin(last, in: store)
		drag.hover(.row(second, below: false))
		drag.hover(.row(second, below: true))
		try verify(messages.last == "Moved below Chapter 2.")
		drag.hover(.row(fourth, below: true))
		try verify(messages.last == "Moved to Bottom.")
		drag.cancel()
		try verify(store.visible == files)

		store.metadata.togglePin(first)
		_ = drag.begin(last, in: store)
		try verify(!drag.hover(.row(first, below: false)) && messages.last == "Can't move here.")
		try verify(!drag.drop(.row(first, below: false)) && store.visible == files)
		try verify(!store.moveItem(last, into: storage.root, position: 5))
		try verify(!store.moveItem(last, into: storage.root, position: 0))
		try verify(store.moveItem(last, into: storage.root, position: 1))
		try verify(store.visible == [first, last, second, third, fourth])
		store.search = "Chapter"
		try verify(!store.moveFromKeyboard(.down, focusedRow: last))
		try verify(!store.moveItem(last, into: storage.root, position: 3))
		store.search = ""
		// Introduce folder rows after testing the document-only pin boundaries.
		let folder = try storage.create("Book Drafts", in: storage.root, folder: true)
		let other = try storage.create("Published", in: storage.root, folder: true)
		let preface = try storage.create("Preface", in: folder, folder: false)
		let ending = try storage.create("Afterword", in: folder, folder: false)
		try store.applyCloudSnapshot([:], structureChanged: true)
		try verify(store.visible == [first, last, second, third, fourth, folder, other])
		store.move(folder, step: .up)
		try verify(store.selected == folder && store.selectedDocument == nil)
		try verify(store.visible == [first, last, second, third, folder, fourth, other])
		try verify(messages.last == "Moved above Chapter 4.")
		store.move(folder, step: .down)
		store.setPresentation(.list)
		store.listExpansion.insert(folder)
		try verify(!store.moveFromKeyboard(.up, focusedRow: preface))
		store.metadata.setSort(DocumentSort(field: .manual), for: folder)
		let rootOrder = store.sort.manualOrder
		store.select(folder)
		try verify(store.moveFromKeyboard(.up, focusedRow: preface))
		try verify(store.children(in: folder) == [preface, ending] && store.selected == preface)
		try verify(store.sort.manualOrder == rootOrder)
		store.move(preface, step: .down)
		try verify(store.children(in: folder) == [ending, preface])
		try verify(!store.moveItem(folder, into: folder))
		_ = drag.begin(last, in: store)
		try verify(drag.rowTarget(folder, y: 20, height: 40) == .folder(folder))
		try verify(drag.rowTarget(folder, y: 5, height: 40) == .row(folder, below: false))
		drag.cancel()
		store.metadata.toggleInclusion(last)
		guard let session = store.open(last) else { throw CheckFailure() }
		session.buffer.selection = NSRange(location: 6, length: 0)
		let saved = store.metadata.details(for: last)
		store.metadata.setSort(DocumentSort(field: .manual), for: folder)
		try verify(store.moveItem(last, into: folder, position: 2))
		guard let moved = session.url else { throw CheckFailure() }
		try verify(store.visible == [ending, moved, preface] && messages.last == "Moved into Book Drafts.")
		try verify(store.metadata.details(for: moved) == saved && store.selected == moved && session.buffer.selection.location == 6)
		try verify(try String(contentsOf: moved, encoding: .utf8) == text)
		_ = drag.begin(moved, in: store)
		try verify(drag.hover(.folder(other)) && messages.last == "Moved into Published.")
		try verify(drag.hover(.folder(storage.root)) && messages.last == "Moved into On My Mac.")
		try verify(session.url == moved)
		let beforeDrop = messages.count
		try verify(drag.drop(.folder(storage.root)) && messages.count == beforeDrop)
		try verify(session.url == last && messages.last == "Moved into On My Mac.")
		try verify(store.metadata.details(for: last) == saved)
		let existing = try storage.create("Chapter 5", in: other, folder: false)
		let before = messages.count
		try verify(!store.moveItem(last, into: other))
		try verify(store.failure != nil && session.url == last && messages.count == before)
		try verify(try Data(contentsOf: existing).isEmpty)
		store.finish(session)
		print("Continuous placement feedback, cancellation, pin boundaries, positions, folders and collision handling passed")
	}

	@MainActor private static func checkHeldNavigation(_ store: DocumentStore, files: [URL]) throws {
		let drag = store.documentDrag
		let source = files[3], previous = files[2]
		drag.navigate(to: previous, in: store)
		drag.hold(source)
		drag.release(source)
		try verify(drag.source == nil && store.visible == files)
		drag.hold(source)
		drag.navigate(to: previous, in: store)
		drag.endHold(source)
		drag.release(source)
		try verify(drag.source == nil && store.visible == files)

		// A native drag can start only after the first row change. The
		// original source and preview must survive that transition.
		drag.hold(source)
		drag.navigate(to: previous, in: store)
		_ = drag.begin(source, in: store)
		drag.release(source)
		try verify(store.visible == files && drag.indicator == .row(previous, below: false))
		try verify(drag.drop(drag.rowTarget(source, y: 20, height: 40)))
		try verify(store.visible[2] == source && store.selected == source)
		_ = drag.begin(source, in: store)
		try verify(drag.drop(drag.rowTarget(previous, y: 20, height: 40)))
		try verify(store.visible == files)
		_ = drag.begin(source, in: store)
		try verify(drag.hover(drag.rowTarget(previous, y: 20, height: 40)))
		try verify(drag.drop(drag.rowTarget(previous, y: 20, height: 40)))
		try verify(store.visible[2] == source)
		store.move(source, step: .down)
		try verify(store.visible == files)
	}
}
