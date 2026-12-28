import Foundation

enum UntitledDocumentChecks {
	@MainActor static func run(root: URL, defaults: UserDefaults) async throws {
		let settings = AppSettings(defaults: defaults)
		try verify(settings.newDocumentDestination == .ask)
		settings.newDocumentDestination = .library
		try verify(AppSettings(defaults: defaults).newDocumentDestination == .library)
		settings.newDocumentDestination = .ask
		let sound = settings.renderSound
		settings.renderSound = false
		defer { settings.renderSound = sound }

		let storage = DocumentStorage(root: root.appendingPathComponent("Library", isDirectory: true))
		let store = DocumentStore(storage: storage, defaults: defaults)
		let manager = store.editorSessions
		let blank = try manager.untitled()
		let draft = try manager.untitled()
		let third = try manager.untitled()
		try verify([blank.title, draft.title, third.title] == ["Untitled", "Untitled 2", "Untitled 3"])
		try verify(blank.prepareToClose() && store.documents.isEmpty && draft.url == nil)
		manager.finish(blank)
		let buffer = draft.buffer
		let text = "Draft with edits"
		buffer.readText = { text }
		buffer.selection = NSRange(location: 5, length: 0)
		buffer.dirty = true
		draft.changed()
		try verify(!draft.prepareToClose() && draft.url == nil && buffer.dirty)
		try verify(try FolderTextCount.count(buffer.currentText).words == 3)
		draft.render.render(draft, settings: settings, fontSize: 16, explicit: false)
		for _ in 0..<100 where draft.render.page == nil { try await Task.sleep(for: .milliseconds(20)) }
		guard let page = draft.render.page else { throw CheckFailure() }
		try verify(page.html.contains(text))
		for format in DocumentExportFormat.allCases {
			var exporter = DocumentExporter()
			exporter.format = format
			if format == .eBraille { exporter.eBraille = EBrailleWriterChecks.publication }
			let copy = root.appendingPathComponent(format.filename(for: "Copy"))
			let plan = try await exporter.prepareExport(source: nil, to: copy, language: "en",
				snapshot: buffer.exportData, title: draft.title)
			try plan.write()
			let contents = try DocumentExportChecks.contents(of: copy, format: format)
			if format == .eBraille {
				let expected = try await LiblouisBridge.shared.translate(text, grade: .grade2)
				try verify(contents.contains(expected))
			} else if format == .brf {
				let expected = try await BRFWriter.write(markdown: text, title: draft.title,
					grade: .grade2, translator: LiblouisBridge.shared)
				try verify(Data(contents.utf8) == expected)
			} else {
				try verify(contents.contains(text))
			}
		}
		try verify(draft.url == nil && buffer.dirty)
		let file = root.appendingPathComponent("Saved.md")
		let target = try ExternalMarkdownDocument(file, creating: true)
		try manager.saveDraft(draft, to: target, replacing: false)
		try verify(draft.buffer === buffer && draft.render.page?.id == page.id)
		try verify(buffer.position == 5 && !buffer.dirty && draft.title == "Saved")
		try verify(try manager.openExternal(file) === draft)
		try verify(try Data(contentsOf: file) == Data(text.utf8))
		do {
			try manager.saveDraft(third, to: target, replacing: true)
			throw CheckFailure()
		} catch LibraryError.exists {}
		let link = root.appendingPathComponent("Same.md")
		try FileManager.default.linkItem(at: file, to: link)
		do {
			try manager.saveDraft(third, to: ExternalMarkdownDocument(link), replacing: true)
			throw CheckFailure()
		} catch LibraryError.exists {}
		try verify(third.url == nil && store.sessions.isEmpty)

		store.create("Book", parent: storage.root, folder: true)
		let folder = store.directory
		try store.saveToLibrary(third, name: "Chapter", parent: folder)
		try verify(third.libraryURL?.deletingLastPathComponent().path == folder.path)
		let edits = "Changes for the Library"
		buffer.readText = { edits }
		buffer.dirty = true
		draft.changed()
		do {
			try store.saveToLibrary(draft, name: "Chapter", parent: folder)
			throw CheckFailure()
		} catch LibraryError.exists {}
		try verify(draft.externalDocument != nil && buffer.dirty && buffer.currentText == edits)
		try store.saveToLibrary(draft, name: "Next", parent: folder)
		guard let copy = draft.libraryURL else { throw CheckFailure() }
		try verify(store.session(for: copy) === draft && draft.externalDocument == nil)
		try verify(draft.buffer === buffer && buffer.position == 5 && !buffer.dirty)
		try verify(try Data(contentsOf: copy) == Data(edits.utf8))
		buffer.readText = { "Library autosave" }
		buffer.dirty = true
		draft.changed()
		try await Task.sleep(for: .milliseconds(850))
		try verify(try String(contentsOf: copy, encoding: .utf8) == "Library autosave")
		try verify(try String(contentsOf: file, encoding: .utf8) == text)
		store.finish(draft)
		try verify(store.open(copy)?.buffer.position == 5)
		print("Untitled naming, preferences, previews, exports, first saves, collisions and independent Library copies passed")
	}
}
