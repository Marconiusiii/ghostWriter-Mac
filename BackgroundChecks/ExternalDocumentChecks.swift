import Foundation

enum ExternalDocumentChecks {
	@MainActor static func run(root: URL, defaults: UserDefaults) async throws {
		let library = DocumentStorage(root: root.appendingPathComponent("Library", isDirectory: true))
		let store = DocumentStore(storage: library, defaults: defaults)
		let manager = store.editorSessions
		let file = root.appendingPathComponent("Chapter.MARKDOWN")
		let original = Data("First draft".utf8)
		try original.write(to: file)
		try verify(!store.containsLibraryFile(file))
		try verify(store.containsLibraryFile(library.root.appendingPathComponent("Story.md")))
		let alias = root.appendingPathComponent("Link.md")
		try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
		let session = try manager.openExternal(file)
		try verify(try manager.openExternal(alias) === session)
		try verify(store.sessions.isEmpty && store.documents.isEmpty)
		var edited = false
		session.editedStateChanged = { edited = $0 }
		let updated = "Unsaved chapter text"
		session.buffer.readText = { updated }
		session.buffer.selection = NSRange(location: 6, length: 0)
		session.buffer.dirty = true
		session.changed()
		try await Task.sleep(for: .milliseconds(650))
		try verify(edited && !session.prepareToClose())
		try verify(try FolderTextCount.count(session.buffer.currentText).words == 3)
		let settings = AppSettings(defaults: defaults)
		let sound = settings.renderSound
		settings.renderSound = false
		defer { settings.renderSound = sound }
		session.render.render(session, settings: settings, fontSize: 16, explicit: false)
		for _ in 0..<100 where session.render.page == nil { try await Task.sleep(for: .milliseconds(20)) }
		try verify(session.render.page?.html.contains(updated) == true)
		var export = DocumentExporter()
		for format in DocumentExportFormat.allCases {
			export.format = format
			if format == .eBraille { export.eBraille = EBrailleWriterChecks.publication }
			let copy = root.appendingPathComponent(format.filename(for: "Copy"))
			let plan = try await export.prepareExport(source: file, to: copy, language: "en",
				snapshot: session.buffer.exportData, title: file.deletingPathExtension().lastPathComponent)
			try plan.write()
			let contents = try DocumentExportChecks.contents(of: copy, format: format)
			if format == .eBraille {
				let expected = try await LiblouisBridge.shared.translate(updated, grade: .grade2)
				try verify(contents.contains(expected))
			} else if format == .brf {
				let expected = try await BRFWriter.write(markdown: updated, title: file.deletingPathExtension().lastPathComponent,
					grade: .grade2, translator: LiblouisBridge.shared)
				try verify(Data(contents.utf8) == expected)
			} else {
				try verify(contents.contains(updated))
			}
		}
		do {
			try await export.prepareExport(source: file, to: alias, language: "en", snapshot: session.buffer.exportData).write()
			throw CheckFailure()
		} catch DocumentExporter.Failure.sameFile {}
		let linked = root.appendingPathComponent("Same.md")
		try FileManager.default.linkItem(at: file, to: linked)
		do {
			try await export.prepareExport(source: file, to: linked, language: "en", snapshot: session.buffer.exportData).write()
			throw CheckFailure()
		} catch DocumentExporter.Failure.sameFile {}
		try verify(try Data(contentsOf: file) == original)
		try verify(session.save() && !edited && !session.buffer.dirty)
		try verify(try Data(contentsOf: file) == Data(updated.utf8))
		manager.finish(session)
		try verify(session.externalDocument == nil)
		let reopened = try manager.openExternal(file)
		try verify(reopened.buffer.position == 6)
		let competing = Data("Changed elsewhere".utf8)
		try competing.write(to: file, options: .atomic)
		reopened.buffer.text = "An unsaved change"
		reopened.buffer.dirty = true
		try verify(!reopened.save() && reopened.buffer.dirty && reopened.failure?.contains("Export") == true)
		try verify(try Data(contentsOf: file) == competing)
		manager.finish(reopened)
		for name in ["Wrong.txt", "Invalid.md"] {
			let invalid = root.appendingPathComponent(name)
			try Data([0xff]).write(to: invalid)
			do {
				_ = try manager.openExternal(invalid)
				throw CheckFailure()
			} catch let error as CocoaError {
				try verify(error.code == (name == "Wrong.txt" ? .fileReadUnsupportedScheme : .fileReadInapplicableStringEncoding))
			}
		}
		try verify(manager.all.isEmpty)
		print("External opening, unsaved rendering, counting, export, explicit save, cursor and conflict protection passed")
	}
}
