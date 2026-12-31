import Foundation

enum StylesheetLibraryChecks {
	static func run(root: URL) async throws {
		let suite = UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let local = DocumentStorage(root: root.appendingPathComponent("Local", isDirectory: true))
		let cloud = DocumentStorage(root: root.appendingPathComponent("Cloud", isDirectory: true), cloud: true)
		try local.prepare()
		try cloud.prepare()
		let storage = StylesheetStorage(root: cloud.root)
		let original = root.appendingPathComponent("Sea.css")
		let missing = root.appendingPathComponent("Unavailable.css")
		let css = "h1 { color: navy }"
		let fresh = "h1 { color: purple }"
		let legacy = AppSettings(defaults: defaults)
		for url in [original, missing] {
			try Data(css.utf8).write(to: url)
			let draft = try await legacy.prepareStylesheet(url)
			try await legacy.saveStylesheet(draft)
		}
		legacy.defaultStyle = .custom(legacy.cssStylesheets[0])
		try FileManager.default.removeItem(at: missing)
		let settings = AppSettings(defaults: defaults)
		let library = settings.stylesheetLibrary
		defer { library.suspend() }
		await library.connect(to: cloud)
		try verify(settings.defaultStyle.key == legacy.defaultStyle.key && library.files.count == 2)
		guard let first = try storage.load().entries.first else { throw CheckFailure() }
		try verify(first.css == css && first.name == "Sea.css")
		try await settings.removeStylesheet(.custom(library.files[1]))
		var draft = try await settings.prepareStylesheet(original)
		draft.name = "Coast"
		draft.description = "Blue headings"
		try await settings.saveStylesheet(draft)
		try verify(settings.defaultStyle.name == "Coast" && library.files.count == 1)
		let link = settings.defaultStyle
		try CoordinatedFileAccess.write(original, options: .forReplacing) { url in
			try Data(fresh.utf8).write(to: url, options: .atomic)
		}
		for _ in 0..<100 where library.files.first?.snapshot?.css != fresh {
			try await Task.sleep(for: .milliseconds(40))
		}
		guard let latest = try storage.load().entries.first else { throw CheckFailure() }
		try verify(latest.css == fresh && latest.id == first.id, "Coordinated source update")
		try Data("@import 'other.css';".utf8).write(to: original)
		await library.refresh()
		try verify(try await settings.defaultStyle.sampleDocument().contains(fresh))
		try FileManager.default.removeItem(at: original)
		await library.refresh()
		try verify(try storage.load().entries == [latest])
		let remote = PortableStylesheet(id: latest.id, name: "Pacific", description: "Teal headings", css: "h1 { color: teal }")
		try storage.write(remote, replacing: latest)
		await library.refresh()
		try verify(settings.currentStyle(link).name == "Pacific" && settings.defaultStyle.styleDescription == remote.description)
		try Data(css.utf8).write(to: original)
		await library.refresh()
		try verify(try storage.load().entries == [remote])
		try verify(try await settings.defaultStyle.sampleDocument().contains(remote.css))
		let staleURL = storage.folder.appendingPathComponent("Pacific.ghostwriter-css.json")
		let waitingURL = storage.folder.appendingPathComponent("." + staleURL.lastPathComponent + ".icloud")
		try FileManager.default.moveItem(at: staleURL, to: waitingURL)
		await library.refresh()
		try verify(library.files.first?.snapshot == remote && settings.defaultStyle.key == link.key)
		try FileManager.default.moveItem(at: waitingURL, to: staleURL)
		await library.refresh()
		try await verifyExports(root, settings, link, remote.css)

		await library.connect(to: local)
		try verify(library.files.isEmpty && !FileManager.default.fileExists(atPath: StylesheetStorage(root: local.root).folder.path))
		await library.connect(to: cloud)
		try verify(library.files.count == 1 && library.files.first?.snapshot == remote)
		library.suspend()
		let reopened = AppSettings(defaults: defaults)
		defer { reopened.stylesheetLibrary.suspend() }
		await reopened.stylesheetLibrary.connect(to: cloud)
		try verify(reopened.defaultStyle.key == link.key && reopened.defaultStyle.name == "Pacific")
		try await reopened.removeStylesheet(reopened.defaultStyle)
		await reopened.stylesheetLibrary.refresh()
		try verify(try storage.load().entries.isEmpty && reopened.cssStylesheets.isEmpty && reopened.defaultStyle == .ghostWriter)
		try verify(try String(contentsOf: original, encoding: .utf8) == css)

		try storage.write(remote)
		await reopened.stylesheetLibrary.refresh()
		guard let portable = reopened.cssStylesheets.first else { throw CheckFailure() }
		try verify(!portable.hasSource)
		var edit = CustomStylesheet.Draft(file: portable, name: "Seaside", importing: false)
		edit.description = "Accessible teal"
		try await reopened.saveStylesheet(edit)
		try verify(try storage.load().entries.first?.name == "Seaside")
		try await verifyExports(root, reopened, link, remote.css)
		do {
			try await reopened.saveStylesheet(edit)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.changed {}
		reopened.defaultStyle = .custom(reopened.cssStylesheets[0])
		let selected = try PropertyListDecoder().decode(DocumentStyle.self,
			from: PropertyListEncoder().encode(reopened.defaultStyle))
		try verify(try await reopened.currentStyle(selected).sampleDocument().contains(remote.css))
		guard let current = try storage.load().entries.first else { throw CheckFailure() }
		try storage.delete(current)
		await reopened.stylesheetLibrary.refresh()
		try verify(reopened.defaultStyle == .ghostWriter && reopened.cssStylesheets.isEmpty)
		let newImport = try await reopened.prepareStylesheet(original)
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			try await reopened.saveStylesheet(newImport)
		}
		do {
			try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}
		try verify(try storage.load().entries.isEmpty)
		try await reopened.saveStylesheet(newImport)
		try verify(try storage.load().entries.first?.css == css)
		try await reopened.removeStylesheet(.custom(reopened.cssStylesheets[0]))
		try verify(try storage.load().entries.isEmpty)
		print("CSS migration, source updates, offline copies, synchronized renames, conflicts, HTML and EPUB passed")
	}

	private static func verifyExports(_ root: URL, _ settings: AppSettings, _ stale: DocumentStyle, _ css: String) async throws {
		let chapters = try CompilationTextExportChecks.chapters(in: root)
		for format in [DocumentExportFormat.html, .epub] {
			var options = DocumentExporter(format: format)
			options.style = stale
			options.epubStyle = stale
			var compilation = CompilationExportSettings(format: format)
			compilation.current.exporter = options
			let request = compilation.request(settings: settings, presentation: PresentationStyle())
			settings.refreshStyles(in: &options)
			let single = root.appendingPathComponent(format.filename(for: "Single"))
			let book = root.appendingPathComponent(format.filename(for: "Book"))
			try options.write(source: nil, to: single, language: "en", snapshot: Data("# Owls".utf8))
			try await request.write(title: "Book", sources: chapters, root: root, to: book, canWriteCompanion: true)
			for file in [single, book] {
				let data = try Data(contentsOf: file)
				let output = try format == .epub ? EPUBExportChecks.inspect(data)["OEBPS/style.css"] : data
				try verify(String(decoding: output ?? Data(), as: UTF8.self).contains(css))
			}
		}
	}
}
