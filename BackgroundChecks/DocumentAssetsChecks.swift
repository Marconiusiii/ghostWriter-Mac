import Foundation

enum DocumentAssetsChecks {
	static func run(root: URL, defaults: UserDefaults) async throws {
		let fm = FileManager.default
		let desktop = root.appendingPathComponent("Desktop", isDirectory: true)
		let library = root.appendingPathComponent("Library", isDirectory: true)
		let offline = root.appendingPathComponent("Offline", isDirectory: true)
		try fm.createDirectory(at: desktop, withIntermediateDirectories: true)
		let page = desktop.appendingPathComponent("Article.md")
		let image = desktop.appendingPathComponent("map.svg")
		let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0L1 1"/></svg>"#.utf8)
		let encoded = svg.base64EncodedString()
		let markdown = """
		# Directions

		![Route](map.svg "Plan")

		![Tactile][graphic]

		[graphic]: map.svg

		<img src="map.svg" alt="Overview">

		![Owl](https://example.org/owl.jpg)

		[Ordinary](map.svg)

		~~~markdown
		![Example](map.svg)
		~~~
		"""
		try Data(markdown.utf8).write(to: page)
		try svg.write(to: image)
		let settings = AppSettings(defaults: defaults)
		let sound = settings.renderSound
		let live = settings.liveRendering
		settings.renderSound = false
		settings.liveRendering = true
		let grant = try await settings.projectFolders.add(desktop)
		defer {
			settings.renderSound = sound
			settings.liveRendering = live
			settings.projectFolders.remove(grant)
		}
		let store = DocumentStore(storage: DocumentStorage(root: library), defaults: defaults)
		let editor = try store.editorSessions.openExternal(page)
		editor.buffer.selection = NSRange(location: markdown.utf16.count, length: 0)
		editor.render.render(editor, settings: settings, fontSize: 16)
		try await wait { editor.render.page?.html.contains(encoded) == true }
		let previous = editor.render.page?.id
		try store.saveToLibrary(editor, name: "Article", parent: store.root)
		guard let copy = editor.libraryURL else { throw CheckFailure() }
		let updated = try String(contentsOf: copy, encoding: .utf8)
		try verify(updated.contains("Article-images/") && updated.contains("Plan") && updated.contains("alt=\"Overview\""), updated)
		try verify(updated.contains("[Ordinary](map.svg)") && updated.contains("![Example](map.svg)") && updated.contains("https://example.org/owl.jpg"))
		try verify(editor.buffer.currentText == updated && editor.buffer.selection.location == updated.utf16.count)
		try verify(try String(contentsOf: page, encoding: .utf8) == markdown)
		try verify(try Data(contentsOf: image) == svg)
		try fm.moveItem(at: desktop, to: offline)
		settings.projectFolders.remove(grant)
		try await wait { editor.render.page?.id != previous && editor.render.page?.html.contains(encoded) == true }
		store.finish(editor)
		guard let reopened = store.open(copy) else { throw CheckFailure() }
		reopened.render.render(reopened, settings: settings, fontSize: 16)
		try await wait { reopened.render.page?.html.contains(encoded) == true }
		var exporter = DocumentExporter()
		exporter.format = .html
		let target = root.appendingPathComponent("Article.html")
		func check(_ url: URL) throws {
			try exporter.write(source: url, to: target, language: "en")
			let html = try String(contentsOf: target, encoding: .utf8)
			try verify(html.contains(encoded) && html.contains("alt=\"Route\""), html)
		}
		try check(copy)
		store.finish(reopened)
		print("External render, Library save, offline reopen, live preview and embedded HTML passed")
		let lost = "![Route](map.svg)"
		let draft = try store.editorSessions.untitled(text: lost)
		try store.saveToLibrary(draft, name: "Older", parent: library)
		guard let older = draft.libraryURL else { throw CheckFailure() }
		let unavailable = try exporter.prepare(source: older, to: target, language: "en")
		try verify(unavailable.review.missingImages == ["map.svg"])
		let found = DocumentAssets.locate(unavailable.review.missingImages, in: offline)
		let once = try DocumentAssets.$selected.withValue(found) {
			try exporter.prepare(source: older, to: target, language: "en")
		}
		try verify(!once.review.required && String(decoding: once.data, as: UTF8.self).contains(encoded))
		try verify(try String(contentsOf: older, encoding: .utf8) == lost)
		let plan = try DocumentAssets.Plan(lost, images: found).named(for: older)
		var requests = 0
		draft.render.recoverImages = { missing, _ in
			requests += 1
			return DocumentAssets.locate(missing, in: offline)
		}
		draft.render.render(draft, settings: settings, fontSize: 16, explicit: false)
		try await wait { draft.render.page != nil }
		try verify(requests == 0)
		draft.render.render(draft, settings: settings, fontSize: 16)
		try await wait { draft.render.page?.html.contains(encoded) == true }
		try verify(requests == 1 && draft.buffer.currentText == lost)
		let conflict = try store.editorSessions.untitled(text: lost)
		try store.saveToLibrary(conflict, name: "Conflict", parent: library)
		guard let renamed = conflict.libraryURL else { throw CheckFailure() }
		store.finish(conflict)
		let other = Data("Newer edit".utf8)
		try other.write(to: renamed)
		do {
			try store.repairImages(plan, in: renamed)
			throw CheckFailure()
		} catch LibraryError.changed {}
		try verify(try Data(contentsOf: renamed) == other)
		try verify(!fm.fileExists(atPath: library.appendingPathComponent(plan.directory).path))
		try store.repairImages(plan, in: older)
		try verify(draft.buffer.currentText == plan.text)
		store.finish(draft)
		try check(older)
		let shared = try store.editorSessions.untitled(text: updated)
		try store.saveToLibrary(shared, name: "Shared", parent: library)
		guard let sibling = shared.libraryURL else { throw CheckFailure() }
		store.finish(shared)
		store.discard(sibling)
		guard let discarded = store.deleted.first else { throw CheckFailure() }
		try check(discarded)
		try check(copy)
		store.restore(discarded)
		try check(sibling)
		try verify(try !fm.contentsOfDirectory(atPath: store.storage.trash.path).contains { $0.contains("-images") || $0.hasPrefix(DocumentAssets.prefix) })
		store.discard(sibling)
		guard let toDelete = store.deleted.first else { throw CheckFailure() }
		store.purge(toDelete)
		try check(copy)
		let existing = Set(store.documents)
		store.duplicate(copy)
		guard let duplicate = store.documents.first(where: { !existing.contains($0) }) else { throw CheckFailure() }
		try check(duplicate)
		try verify(try String(contentsOf: duplicate, encoding: .utf8) != updated)
		store.create("New", parent: library, folder: true)
		let folder = store.directory
		try verify(store.transfer([copy, duplicate], operation: .paste(folder)))
		try verify(store.selection.count == 2)
		for pasted in store.selection { try check(pasted) }
		guard let moved = store.relocate(copy, parent: folder, name: "Renamed") else { throw CheckFailure() }
		try check(moved)
		store.discard(moved)
		guard let trashed = store.deleted.first else { throw CheckFailure() }
		try check(trashed)
		store.restore(trashed)
		try check(moved)
		let migrated = root.appendingPathComponent("Migrated", isDirectory: true)
		try fm.createDirectory(at: migrated, withIntermediateDirectories: true)
		let transfer = try DocumentMigration(source: library, destination: migrated, folderName: "Copy").copy()
		try check(transfer.folder.appendingPathComponent("New/Renamed.md"))
		store.discard(moved)
		guard let last = store.deleted.first else { throw CheckFailure() }
		store.purge(last)
		try verify(try !fm.contentsOfDirectory(atPath: store.storage.trash.path).contains { $0.contains("-images") || $0.hasPrefix(DocumentAssets.prefix) })
		try check(duplicate)
		try check(older)
		print("One-time recovery, permanent repair, duplication, rename, move, restore, purge and migration passed")
	}

	private static func wait(_ condition: () -> Bool) async throws {
		for _ in 0..<200 {
			if condition() { return }
			try await Task.sleep(for: .milliseconds(20))
		}
		throw CheckFailure()
	}
}
