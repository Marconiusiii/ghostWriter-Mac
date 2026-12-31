import Foundation

enum PresentationStyleStorageChecks {
	static func run(root: URL, defaults: UserDefaults) async throws {
		let local = DocumentStorage(root: root.appendingPathComponent("Local", isDirectory: true))
		let other = DocumentStorage(root: root.appendingPathComponent("Other", isDirectory: true))
		try local.prepare()
		try other.prepare()
		let storage = PresentationStyleStorage(root: local.root)
		let remote = PresentationStyleStorage(root: other.root)
		let entry = PresentationStyleFile(name: "Conference", style: PresentationStyle())
		let bytes = try entry.encoded()
		var object = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
		object.removeValue(forKey: "version")
		defaults.set(try JSONSerialization.data(withJSONObject: [object]), forKey: "presentationStyles")
		defaults.set(entry.id, forKey: "presentationTheme")
		let library = DocumentStore(storage: local, defaults: defaults)
		await library.restorePreferredLibrary()
		let store = library.presentationStyles
		try verify(store.selected == entry && store.custom == [entry], store.problem ?? "Migration")
		try verify(defaults.data(forKey: "presentationStyles") == nil)
		try verify(try storage.load().entries == [entry])
		try verify(try !local.items(in: local.root).contains(storage.folder))
		try storage.merge([entry])
		try verify(try storage.load().entries.count == 1)
		let duplicate = PresentationStyleFile(name: entry.name, style: entry.style)
		try remote.write(duplicate)
		try await library.changeRoot(to: other, copy: true)
		try verify(store.custom.count == 2 && Set(store.custom.map(\.name)) == ["Conference", "Conference 2"])
		try verify(library.folders.isEmpty)
		try await library.changeRoot(to: local, copy: false)
		try verify(store.selected == entry)
		let session = PresentationStyleSession(entry, store: store)
		session.draft[.body].size = 32
		try verify(session.changed && session.canSave)
		try await session.save()
		try verify(!session.changed && store.selected.style[.body].size == 32)
		do {
			try storage.write(entry, replacing: entry)
			throw CheckFailure()
		} catch PresentationStyleStorage.Failure.changed {}
		do {
			try storage.delete(entry)
			throw CheckFailure()
		} catch PresentationStyleStorage.Failure.changed {}
		try verify(try storage.load().entries.first == session.original)
		let old = storage.folder.appendingPathComponent(entry.id + ".json")
		let named = storage.folder.appendingPathComponent("Conference 2.ghostwriter-ppt.json")
		let fm = FileManager.default
		let readable = storage.folder.appendingPathComponent("Conference.ghostwriter-ppt.json")
		try verify(fm.fileExists(atPath: readable.path) && !fm.fileExists(atPath: old.path))
		try fm.moveItem(at: readable, to: old)
		await store.refresh()
		try verify(store.selected == session.original && fm.fileExists(atPath: old.path))
		try storage.write(session.original, replacing: session.original)
		try verify(fm.fileExists(atPath: readable.path) && !fm.fileExists(atPath: old.path))
		var renamed = session.original
		renamed.name = "Conference 2"
		try storage.write(renamed, replacing: session.original)
		try verify(fm.fileExists(atPath: named.path) && !fm.fileExists(atPath: readable.path))
		await store.refresh()
		try verify(store.selected == renamed && store.problem == nil)
		try verify(try local.items(in: local.root).isEmpty)
		try fm.copyItem(at: named, to: old)
		let conflictSnapshot = try storage.load()
		try verify(conflictSnapshot.problem != nil && conflictSnapshot.entries.isEmpty)
		do {
			try storage.delete(renamed)
			throw CheckFailure()
		} catch PresentationStyleStorage.Failure.unavailable {}
		try fm.removeItem(at: old)
		try storage.write(entry, replacing: renamed)
		try verify(!fm.fileExists(atPath: named.path) && fm.fileExists(atPath: readable.path))
		try verify(try storage.load().entries == [entry])
		try storage.delete(entry)
		try verify(!fm.fileExists(atPath: readable.path))
		try storage.write(entry)
		object["version"] = 99
		let invalid = storage.folder.appendingPathComponent(UUID().uuidString + ".json")
		try JSONSerialization.data(withJSONObject: object).write(to: invalid)
		let snapshot = try storage.load()
		try verify(snapshot.entries.count == 1 && snapshot.problem != nil)
		let conflict = DocumentStorage(root: root.appendingPathComponent("Unrelated", isDirectory: true))
		try conflict.prepare()
		let occupied = PresentationStyleStorage(root: conflict.root)
		try FileManager.default.createDirectory(at: occupied.folder, withIntermediateDirectories: false)
		try Data("My notes".utf8).write(to: occupied.folder.appendingPathComponent("Notes.md"))
		try verify(!PresentationStyleStorage.managed(occupied.folder))
		do {
			try occupied.write(entry)
			throw CheckFailure()
		} catch PresentationStyleStorage.Failure.collision {}
		var portable = entry.style
		portable[.body].family = "GhostWriter Missing Typeface"
		portable[.body].fallback = .georgia
		try verify(portable.resolvedFonts()[.body].family == "Georgia")
		try verify(portable[.body].family == "GhostWriter Missing Typeface")
		try verify(!portable.fontSubstitutions.isEmpty)
		print("PowerPoint style migration, storage, isolation, stale edits, version checks and font fallback passed")
	}
}
