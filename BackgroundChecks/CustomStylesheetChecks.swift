import Foundation

enum CustomStylesheetChecks {
	static func run(root: URL) async throws {
		let suite = UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let settings = AppSettings(defaults: defaults)
		try verify(settings.defaultStyle == .ghostWriter && settings.renderSound && settings.renderZoom == 100)
		settings.renderZoom = 150
		settings.renderSound = false
		let file = root.appendingPathComponent("Author.css")
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		try await BuiltInStylesheetChecks.run()
		try await checkPreviewAppearances(file: file, settings: settings)
		let css = "body {color:navy} @media print { body {color:black} }"
		try css.write(to: file, atomically: true, encoding: .utf8)
		settings.defaultStyle = .custom(try CustomStylesheet(url: file))
		let reopened = AppSettings(defaults: defaults)
		try verify(reopened.defaultStyle == settings.defaultStyle && !reopened.renderSound)
		try verify(reopened.renderZoom == 150 && reopened.zoom == 100)
		var style = reopened.defaultStyle
		try verify(try style.resolve() == .custom(css))
		let updated = "h1 { color: teal; }"
		try updated.write(to: file, atomically: true, encoding: .utf8)
		try verify(try style.resolve() == .custom(updated))

		try await checkLibrary(file: file, css: updated, root: root)

		let storage = DocumentStorage(root: root.appendingPathComponent("Library", isDirectory: true))
		let store = DocumentStore(storage: storage, defaults: defaults)
		store.create("Chapter", parent: store.root, folder: false)
		guard let url = store.selected, let session = store.open(url) else { throw CheckFailure() }
		session.buffer.readText = { "# Unpublished" }
		session.buffer.selection = NSRange(location: 3, length: 2)
		var presentations = 0
		session.render.presentWindow = { presentations += 1 }
		session.render.render(session, settings: reopened, fontSize: 16)
		for _ in 0..<200 where session.render.page == nil && session.render.error == nil {
			try await Task.sleep(for: .milliseconds(10))
		}
		let html = session.render.page?.html ?? ""
		try verify(html.contains("<h1>Unpublished</h1>") && html.contains(updated), session.render.error ?? "")
		try verify(presentations == 1)
		let original = session.render.page?.id
		session.render.render(session, settings: reopened, fontSize: 16, explicit: false)
		for _ in 0..<200 where session.render.page?.id == original && session.render.error == nil {
			try await Task.sleep(for: .milliseconds(10))
		}
		try verify(session.render.isShowing && session.render.page?.id != original && presentations == 1)
		session.render.closePreview()
		try verify(!session.closed && !session.render.isShowing && session.buffer.selection == NSRange(location: 3, length: 2))
		try verify(try String(contentsOf: url, encoding: .utf8).isEmpty)
		store.finish(session)

		for invalid in ["@import 'other.css';", "p{background:url(pic.png)}", "</STYLE><p>Injected</p>"] {
			try invalid.write(to: file, atomically: false, encoding: .utf8)
			do {
				_ = try CustomStylesheet.contents(at: file)
				throw CheckFailure()
			} catch is CustomStylesheet.Failure {}
		}
		try FileManager.default.removeItem(at: file)
		do {
			_ = try style.resolve()
			throw CheckFailure()
		} catch is CustomStylesheet.Failure {}
		print("Custom CSS selection, persistence, rereading, render snapshots, zoom and file errors passed")
	}

	private static func checkPreviewAppearances(file: URL, settings: AppSettings) async throws {
		let appearance = settings.appearance
		let originalStyle = settings.defaultStyle
		for style in DocumentStyle.builtIns {
			let html = try await style.sampleDocument()
			try verify(html.contains("color-scheme: light dark") && html.contains("prefers-color-scheme: dark"))
		}
		let plain = try await DocumentStyle.none.sampleDocument()
		try verify(!plain.contains("<style>"))
		let fixed = "body { color: black; background: white; }"
		let adaptive = fixed + "\n@media (prefers-color-scheme: dark) { body { color: white; background: black; } }"
		try Data(fixed.utf8).write(to: file)
		var style = DocumentStyle.custom(try CustomStylesheet(url: file))
		for css in [fixed, adaptive, fixed] {
			try Data(css.utf8).write(to: file, options: .atomic)
			let sample = try await style.sampleDocument()
			try verify(sample.contains("<style>" + css + "</style>"))
			try verify(sample.contains("prefers-color-scheme: dark") == (css == adaptive))
			try verify(try style.resolve() == .custom(css))
			try verify(try String(contentsOf: file, encoding: .utf8) == css)
		}
		try verify(settings.appearance == appearance && settings.defaultStyle == originalStyle)
		print("Built-in, unstyled, fixed and adaptive CSS preview source checks passed")
	}

	private static func checkLibrary(file: URL, css: String, root: URL) async throws {
		let suite = UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let settings = AppSettings(defaults: defaults)
		func importFile(_ url: URL, into library: AppSettings) async throws -> DocumentStyle.Key {
			let draft = try await library.prepareStylesheet(url)
			return try await library.saveStylesheet(draft)
		}
		func edit(_ key: DocumentStyle.Key, in library: AppSettings, name: String, description: String = "") async throws {
			guard let file = library.cssStylesheets.first(where: { DocumentStyle.custom($0).key == key }) else {
				throw CheckFailure()
			}
			var draft = CustomStylesheet.Draft(file: file, name: name, importing: false)
			draft.description = description
			try await library.saveStylesheet(draft)
		}
		var draft = try await settings.prepareStylesheet(file)
		try verify(draft.name == file.lastPathComponent && draft.description.isEmpty)
		draft.name = "Cancelled"
		draft.description = "Not saved"
		try verify(settings.cssStylesheets.isEmpty && settings.defaultStyle == .ghostWriter)
		var initial = try await settings.prepareStylesheet(file)
		initial.description = "  A dark heading.  "
		let key = try await settings.saveStylesheet(initial)
		try verify(settings.cssStylesheets.first?.styleDescription == "A dark heading.")
		var legacy = initial.file
		legacy.styleDescription = nil
		var saved = settings.cssStylesheets[0]
		let snapshot = try saved.portable()
		try verify(snapshot.id == saved.savedID && snapshot.css == css && snapshot.description == "A dark heading.")
		let fields = try JSONSerialization.jsonObject(with: snapshot.encoded()) as? [String: Any]
		try verify(Set(fields?.keys.map { $0 } ?? []) == ["version", "id", "name", "description", "css"])
		try verify(try saved.read() == css && settings.cssStylesheets[0].savedID == snapshot.id)
		let legacyData = try PropertyListEncoder().encode([legacy])
		try verify(AppSettings.stylesheets(from: legacyData) == [legacy])
		let builtIns = DocumentStyle.entries([])
		try verify(builtIns.allSatisfy { $0.style.styleDescription?.isEmpty == false })
		let repeated = try await importFile(file, into: settings)
		try verify(settings.cssStylesheets.first?.styleDescription == "A dark heading.")
		try verify(repeated == key && settings.cssStylesheets.count == 1)
		let folder = root.appendingPathComponent("Other", isDirectory: true)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let other = folder.appendingPathComponent(file.lastPathComponent)
		try Data("@import 'missing.css';".utf8).write(to: other)
		do {
			_ = try await importFile(other, into: settings)
			throw CheckFailure()
		} catch CustomStylesheet.Failure.linked {}
		try verify(settings.cssStylesheets.count == 1)
		try Data("body { color: green; }".utf8).write(to: other)
		let second = try await importFile(other, into: settings)
		let entries = DocumentStyle.entries(settings.cssStylesheets)
		try verify(entries.map(\.id) == DocumentStyle.builtIns.map(\.key) + [key, second, .none])
		guard let firstEntry = entries.first(where: { $0.id == key }),
			let secondEntry = entries.first(where: { $0.id == second }) else { throw CheckFailure() }
		try verify(firstEntry.name != secondEntry.name)
		settings.defaultStyle = firstEntry.style
		for invalid in ["  ", "standard", "GHOSTWRITER", "None", "evergreen", "MIDNIGHT LIBRARY", secondEntry.name.uppercased()] {
			do {
				try await edit(key, in: settings, name: invalid)
				throw CheckFailure()
			} catch is CustomStylesheet.RenameFailure {}
		}
		try verify(DocumentStyle.entries(settings.cssStylesheets) == entries)
		try await edit(key, in: settings, name: "  Midnight  ", description: "  Cream text.\nGold links.  ")
		let renamed = DocumentStyle.entries(settings.cssStylesheets)
		guard let changed = renamed.first(where: { $0.id == key }) else { throw CheckFailure() }
		try verify(changed.name == "Midnight")
		try verify(settings.defaultStyle == changed.style)
		try verify(settings.cssStylesheets[0].filename == file.lastPathComponent)
		try verify(try String(contentsOf: file, encoding: .utf8) == css)
		let reopened = AppSettings(defaults: defaults)
		try verify(reopened.defaultStyle.key == key && DocumentStyle.entries(reopened.cssStylesheets) == renamed)
		var cancelled = try await reopened.prepareStylesheet(file)
		try verify(cancelled.name == "Midnight" && cancelled.description == "Cream text.\nGold links.")
		cancelled.description = "Unsaved change"
		try verify(reopened.defaultStyle.styleDescription == "Cream text.\nGold links.")
		let reimported = try await importFile(file, into: reopened)
		try verify(reopened.defaultStyle.styleDescription == "Cream text.\nGold links.")
		try verify(reimported == key && reopened.defaultStyle.name == "Midnight")
		try verify(DocumentStyle.entries(reopened.cssStylesheets).map(\.name) == renamed.map(\.name))
		do {
			try await edit(second, in: reopened, name: "midnight")
			throw CheckFailure()
		} catch CustomStylesheet.RenameFailure.duplicate {}
		try await edit(second, in: reopened, name: "Daylight")
		try verify(reopened.defaultStyle.name == "Midnight")
		try verify(reopened.cssStylesheets[1].styleDescription == nil)
		var rejected = try await reopened.prepareStylesheet(other)
		rejected.name = "Midnight"
		do {
			try await reopened.saveStylesheet(rejected)
			throw CheckFailure()
		} catch CustomStylesheet.RenameFailure.duplicate {}
		try verify(reopened.cssStylesheets.count == 2 && reopened.cssStylesheets[1].displayName == "Daylight")
		for entry in entries {
			let preview = try await entry.style.sampleDocument()
			for element in ["<h1", "<h2", "<p>", "<ul>", "<a ", "<blockquote>", "<code>", "<table"] {
				try verify(preview.contains(element), "Missing preview element: \(element)")
			}
			try verify(preview.contains(css) == (entry.id == key))
		}
		let chapters = try CompilationTextExportChecks.chapters(in: folder)
		var options = DocumentExporter()
		options.style = reopened.defaultStyle
		options.epubStyle = reopened.defaultStyle
		// The trial theme is deliberately outside version control.
		let theme = URL(fileURLWithPath: "appStore/OhCraps-Document.css")
		if FileManager.default.fileExists(atPath: theme.path) {
			let css = try CustomStylesheet.contents(at: theme)
			let style = DocumentStyle.custom(try CustomStylesheet(url: theme))
			try verify(try await style.sampleDocument().contains(css))
			var trial = DocumentExporter()
			trial.style = style
			trial.epubStyle = style
			for format in [DocumentExportFormat.html, .epub] {
				trial.format = format
				let target = folder.appendingPathComponent(format.filename(for: "Oh Craps"))
				try await CompilationFileWriter.write(title: "Oh Craps", sources: chapters, to: target, options: trial)
				let data = try Data(contentsOf: target)
				if format == .epub {
					let parts = try EPUBExportChecks.inspect(data)
					try verify(String(decoding: parts["OEBPS/style.css"] ?? Data(), as: UTF8.self).contains(css))
					try verify(parts.contains { $0.key.hasSuffix(".xhtml") && String(decoding: $0.value, as: UTF8.self).contains("href=\"style.css\"") })
				} else {
					let output = String(decoding: data, as: UTF8.self)
					try verify(output.contains(css) && output.contains("<main>") && output.contains("<h1"))
				}
			}
			print("Oh Craps document CSS in preview, compiled HTML and EPUB passed")
		}
		let edited = "blockquote { border-color: purple; }"
		try Data(edited.utf8).write(to: file, options: .atomic)
		for format in [DocumentExportFormat.html, .epub] {
			options.format = format
			let target = folder.appendingPathComponent(format.filename(for: "Sample"))
			try await CompilationFileWriter.write(title: "Sample", sources: chapters, to: target, options: options)
			let data = try Data(contentsOf: target)
			let output = try format == .epub ? EPUBExportChecks.inspect(data)["OEBPS/style.css"] : data
			try verify(String(decoding: output ?? Data(), as: UTF8.self).contains(edited))
		}
		try Data(css.utf8).write(to: file, options: .atomic)
		try FileManager.default.removeItem(at: other)
		do {
			_ = try await secondEntry.style.sampleDocument()
			throw CheckFailure()
		} catch is CustomStylesheet.Failure {}
		try await reopened.removeStylesheet(reopened.currentStyle(secondEntry.style))
		try verify(reopened.defaultStyle.key == key)
		try await reopened.removeStylesheet(reopened.defaultStyle)
		let empty = AppSettings(defaults: defaults)
		try verify(empty.cssStylesheets.isEmpty && empty.defaultStyle == .ghostWriter)
		try verify(try options.style.resolve() == .custom(css))
		try verify(try String(contentsOf: file, encoding: .utf8) == css)
		print("CSS drafts, saved descriptions, reimport, legacy decoding, duplicate names, previews, saved defaults, compilation HTML and EPUB, and removal passed")
	}
}
