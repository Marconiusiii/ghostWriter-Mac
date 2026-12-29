import Foundation

enum EditorPositionChecks {
	@MainActor static func run(storage: DocumentStorage, defaults: UserDefaults) throws {
		let store = DocumentStore(storage: storage, defaults: defaults)
		store.create("Field notes", parent: storage.root, folder: true)
		let folder = store.directory
		store.create("Observations", parent: folder, folder: false)
		let prefix = "Cafe\u{301} in 東京 👩🏽‍💻\n"
		let fullText = prefix + "The first tram arrives at sunrise."
		let first = store.selected!
		let session = store.open(first)!
		session.buffer.text = fullText
		session.buffer.dirty = true
		session.buffer.selection = NSRange(location: prefix.utf16.count, length: 0)
		store.create("Schedule", parent: folder, folder: false)
		store.select(first)
		try verify(session.buffer.selection.location == prefix.utf16.count)
		store.relocate(folder, parent: storage.root, name: "Journal")
		try verify(session.url?.deletingLastPathComponent().lastPathComponent == "Journal")
		try verify(session.buffer.position == prefix.count && store.saveAll())
		store.finish(session)
		let reopened = DocumentStore(storage: storage, defaults: defaults)
		try verify(reopened.sessions.isEmpty && reopened.location == .folder(storage.root) && reopened.selected == nil)
		guard let entry = reopened.metadata.lastDocument else { throw CheckFailure() }
		try verify(entry == session.url)
		reopened.navigate(.folder(entry.deletingLastPathComponent()))
		reopened.select(entry)
		try verify(reopened.selected == entry)
		let opened = reopened.open(entry)!
		try verify(opened.buffer.text == fullText && opened.buffer.position == prefix.count)
		reopened.discard(entry)
		try verify(opened.closed)
		reopened.restore(reopened.deleted.first { $0.libraryTitle == "Observations" }!)
		let restored = reopened.open(entry)!
		try verify(restored.buffer.position == prefix.count)
		let newer = "A revision made outside the editor."
		try newer.write(to: entry, atomically: true, encoding: .utf8)
		restored.buffer.text = "Unpublished notes."
		restored.buffer.dirty = true
		try verify(!restored.save())
		let disk = try String(contentsOf: entry, encoding: .utf8)
		try verify(restored.failure != nil && disk == newer)
		reopened.saveCopy(restored)
		let recovered = try String(contentsOf: restored.url!, encoding: .utf8)
		let original = try String(contentsOf: entry, encoding: .utf8)
		try verify(restored.failure == nil && !restored.buffer.dirty)
		try verify(recovered == "Unpublished notes." && original == newer)
		print("Unicode cursor restoration, relaunch, folder rename and conflicting saves passed")
	}
}
