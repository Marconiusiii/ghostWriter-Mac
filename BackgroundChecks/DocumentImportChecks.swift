import Foundation

enum DocumentImportChecks {
	static func run(root: URL, defaults: UserDefaults) async throws {
		let fm = FileManager.default
		let site = root.appendingPathComponent("Site", isDirectory: true)
		let source = site.appendingPathComponent("Source", isDirectory: true)
		let output = root.appendingPathComponent("Output", isDirectory: true)
		for directory in [source, output] {
			try fm.createDirectory(at: directory, withIntermediateDirectories: true)
		}
		let settings = AppSettings(defaults: defaults)
		let inputGrant = try await settings.projectFolders.add(site)
		let outputGrant = try await settings.projectFolders.add(output)
		let sound = settings.renderSound
		settings.renderSound = false
		defer {
			settings.renderSound = sound
			settings.projectFolders.remove(inputGrant)
			settings.projectFolders.remove(outputGrant)
		}
		let store = DocumentStore(storage: DocumentStorage(root: root.appendingPathComponent("Library")), defaults: defaults)
		store.create("Articles", parent: store.root, folder: true)
		let folder = store.directory
		let text = source.appendingPathComponent("Café.txt")
		let markdown = source.appendingPathComponent("Café.md")
		let other = source.appendingPathComponent("Other.MARKDOWN")
		let invalid = source.appendingPathComponent("Bad.txt")
		let unsupported = source.appendingPathComponent("Bad.rtf")
		let original = Data("\u{feff}Café  \r\n\t日本語\r\n\r\n".utf8)
		for file in [text, markdown, other, unsupported] { try original.write(to: file) }
		try Data([255, 254, 253]).write(to: invalid)
		let noReview: DocumentImporter.Review = { _, _ in nil }
		var progress: [Int] = []
		let batch = try await store.importDocuments([text, invalid, markdown, unsupported, other], into: folder,
			settings: settings, includeImages: true, progress: { index, _ in progress.append(index) }, review: noReview)
		try verify(progress == [0, 1, 2, 3, 4] && !batch.cancelled)
		try verify(batch.imported.map(\.lastPathComponent) == ["Café.md", "Café 2.md", "Other.md"])
		try verify(batch.failures.map(\.name) == ["Bad.txt", "Bad.rtf"])
		try verify(store.directory == folder && store.visible.count == 3 && store.selected == batch.imported.first)
		for url in batch.imported { try verify(try Data(contentsOf: url) == original) }
		let same = await DocumentImporter.run([markdown], destination: source, settings: settings, includeImages: false,
			progress: { _, _ in }, review: noReview)
		try verify(same.imported.first?.lastPathComponent == "Café 2.md")
		try verify(try Data(contentsOf: markdown) == original)
		let cancel = Task { @MainActor in
			await DocumentImporter.run([text, other, markdown], destination: output, settings: settings, includeImages: false,
				progress: { index, _ in
					if index == 1 { withUnsafeCurrentTask { $0?.cancel() } }
				}, review: noReview)
		}
		let partial = await cancel.value
		try verify(partial.cancelled && partial.failures.isEmpty && partial.imported.count == 1)
		try verify(try fm.contentsOfDirectory(atPath: output.path).count == 1)
		print("Import formats, mixed results, Unicode, line endings, collisions and batch cancellation passed")

		let file = source.appendingPathComponent("Article.mdown")
		let image = source.appendingPathComponent("map.svg")
		let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0L1 1"/></svg>"#.utf8)
		try svg.write(to: image)
		try svg.write(to: site.appendingPathComponent("top.svg"))
		try settings.websiteRoots.set(site, for: file)
		let article = """
		# Travel

		![Route](map.svg "Plan")

		![Map](/top.svg "tactile")

		<img src="\(image.absoluteString)" alt="Local">

		![Other](\(image.path))

		![Owl](https://example.org/owl.jpg)
		"""
		try Data(article.utf8).write(to: file)
		let plain = await DocumentImporter.run([file], destination: output, settings: settings, includeImages: false,
			progress: { _, _ in }, review: noReview)
		guard let unchanged = plain.imported.first else { throw CheckFailure() }
		try verify(try String(contentsOf: unchanged, encoding: .utf8) == article)
		let copied = await DocumentImporter.run([file], destination: output, settings: settings, includeImages: true,
			progress: { _, _ in }, review: noReview)
		let added = try await store.importDocuments([file], into: folder, settings: settings,
			includeImages: true, progress: { _, _ in }, review: noReview)
		guard let local = copied.imported.first, let library = added.imported.first else {
			try verify(false, copied.failures.map(\.reason).joined() + added.failures.map(\.reason).joined())
			throw CheckFailure()
		}
		try verify(try String(contentsOf: file, encoding: .utf8) == article)
		try verify(try Data(contentsOf: image) == svg)
		settings.projectFolders.remove(inputGrant)
		let missing = source.appendingPathComponent("Missing.md")
		try Data("![Recovered](map.svg)".utf8).write(to: missing)
		let before = try fm.contentsOfDirectory(atPath: folder.path)
		let stopped = try await store.importDocuments([missing], into: folder, settings: settings,
			includeImages: true, progress: { _, _ in }, review: noReview)
		try verify(stopped.cancelled && stopped.imported.isEmpty && !store.working)
		try verify(try fm.contentsOfDirectory(atPath: folder.path) == before)
		let repaired = try await store.importDocuments([missing], into: folder, settings: settings,
			includeImages: true, progress: { _, _ in }, review: { _, resources in
				DocumentAssets.locate(resources.missing, in: source)
			})
		guard let located = repaired.imported.first else { throw CheckFailure() }
		try fm.moveItem(at: site, to: root.appendingPathComponent("Offline", isDirectory: true))
		let encoded = svg.base64EncodedString()
		var exporter = DocumentExporter()
		exporter.format = .html
		for url in [local, library, located] {
			let external = url == local
			let session = try external ? store.editorSessions.openExternal(url) : store.open(url)
			guard let session else { throw CheckFailure() }
			session.render.render(session, settings: settings, fontSize: 16)
			for _ in 0..<200 where session.render.page == nil { try await Task.sleep(for: .milliseconds(20)) }
			let count = url == located ? 1 : 4
			try verify(session.render.page?.html.components(separatedBy: encoded).count == count + 1)
			let project = external ? ProjectResourceResolver.Project(document: url, folders: settings.projectFolders.folders) : nil
			let export = try exporter.prepare(source: url, to: root.appendingPathComponent("Copy.html"), language: "en", project: project)
			try verify(!export.review.required)
			try export.write()
			let html = String(decoding: export.data, as: UTF8.self)
			try verify(html.components(separatedBy: encoded).count == count + 1 && !html.contains(source.path))
			if url != located {
				try verify(html.contains("Tactile graphic: Map") && html.contains("title=\"Plan\"") &&
					html.contains("alt=\"Local\"") && html.contains("https://example.org/owl.jpg"))
			}
			store.finish(session)
		}
		print("Library and external imports, recovered images, website roots, offline rendering and HTML exports passed")
	}
}
