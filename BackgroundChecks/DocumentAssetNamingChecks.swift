import Foundation

enum DocumentAssetNamingChecks {
	static func run(root: URL, defaults: UserDefaults) throws {
		let fm = FileManager.default
		try fm.createDirectory(at: root, withIntermediateDirectories: true)
		let parent = root.standardizedFileURL
		let existing = parent.appendingPathComponent("Café-東京-images", isDirectory: true)
		try fm.createDirectory(at: existing, withIntermediateDirectories: false)
		let personal = existing.appendingPathComponent("Original.svg")
		let data = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"/>"#.utf8)
		try data.write(to: personal)
		let library = DocumentStorage(root: parent)
		let store = DocumentStore(storage: library, defaults: defaults)
		let document = parent.appendingPathComponent("Café & 東京.md")
		let draft = try store.editorSessions.untitled(text: "![Garden](rose.svg)\n\nEnd")
		let image = DocumentAssets.Image(data: data, mediaType: "image/svg+xml", fileName: "Red rose.svg")
		let plan = try DocumentAssets.Plan(draft.buffer.currentText, images: ["rose.svg": image])
		try store.saveToLibrary(draft, name: "Café & 東京", parent: parent, assets: plan)
		let folder = parent.appendingPathComponent("Café-東京-images-2", isDirectory: true)
		try verify(DocumentAssetNaming.inventory(folder) == ["Red-rose.svg"])
		try verify(store.directories.contains(existing) && !store.directories.contains(folder))
		try verify(draft.buffer.currentText == "![Garden](Café-東京-images-2/Red-rose.svg)\n\nEnd", draft.buffer.currentText)
		try verify(DocumentAssetNaming.filename("image123.png", used: []) == "image-1.png")
		try verify(DocumentAssetNaming.filename("Rose.svg", used: ["rose.svg"]) == "Rose-2.svg")
		let extra = folder.appendingPathComponent("Personal.txt")
		try Data("Unrelated".utf8).write(to: extra)
		draft.buffer.selection = NSRange(location: draft.buffer.currentText.utf16.count, length: 0)
		guard let renamed = store.relocate(document, parent: parent, name: "Spring Garden") else { throw CheckFailure() }
		let updated = try String(contentsOf: renamed, encoding: .utf8)
		try verify(updated == "![Garden](Spring-Garden-images/Red-rose.svg)\n\nEnd", updated)
		try verify(draft.buffer.currentText == updated && draft.buffer.selection.location == updated.utf16.count)
		try verify(try String(contentsOf: extra, encoding: .utf8) == "Unrelated")
		try verify(!fm.fileExists(atPath: parent.appendingPathComponent("Spring-Garden-images/Personal.txt").path))
		try verify(try Data(contentsOf: personal) == data)
		store.finish(draft)
		let manual = parent.appendingPathComponent("Manual.md")
		try Data("![Example](Café-東京-images/Original.svg)".utf8).write(to: manual)
		try DocumentAssets.purge(manual)
		try verify(try Data(contentsOf: personal) == data)
		let legacy = DocumentAssets.newName()
		let old = parent.appendingPathComponent(legacy)
		try fm.createDirectory(at: old, withIntermediateDirectories: false)
		try data.write(to: old.appendingPathComponent("map.svg"))
		let oldDoc = parent.appendingPathComponent("Old.md")
		let oldText = "![Map](\(legacy)/map.svg)"
		try Data(oldText.utf8).write(to: oldDoc)
		let newDoc = parent.appendingPathComponent("New Map.md")
		try DocumentAssets.duplicate(oldDoc, to: newDoc)
		try verify(try String(contentsOf: newDoc, encoding: .utf8) == "![Map](New-Map-images/map.svg)")
		try verify(try String(contentsOf: oldDoc, encoding: .utf8) == oldText)
		print("Readable names, Unicode, collisions, open editor rename, legacy copies and unrelated file protection passed")
	}
}
