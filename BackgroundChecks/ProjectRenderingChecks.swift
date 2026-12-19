import Foundation

enum ProjectRenderingChecks {
	static func run(root: URL, defaults: UserDefaults) async throws {
		let site = root.appendingPathComponent("Website", isDirectory: true)
		let docs = site.appendingPathComponent("Docs", isDirectory: true)
		try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
		let page = docs.appendingPathComponent("Page.md")
		let image = site.appendingPathComponent("map.svg")
		let other = root.appendingPathComponent("map.svg")
		let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0L1 1"/></svg>"#.utf8)
		try svg.write(to: image)
		try Data("<svg><script>ignored()</script></svg>".utf8).write(to: other)
		try Data("![Route](/map.svg)\n![Outside](\(other.absoluteString))".utf8).write(to: page)
		let settings = AppSettings(defaults: defaults)
		let sound = settings.renderSound
		let live = settings.liveRendering
		settings.renderSound = false
		settings.liveRendering = true
		let folders = settings.projectFolders
		let outer = try await folders.add(root)
		let inner = try await folders.add(site)
		defer {
			folders.remove(inner)
			folders.remove(outer)
			settings.renderSound = sound
			settings.liveRendering = live
		}
		let resources = ProjectRenderResources(document: page, folders: folders.folders)
		let encoded = svg.base64EncodedString()
		for source in ["/map.svg", "../map.svg?v=1#x", image.absoluteString, image.path] {
			let html = MarkdownRenderer.html(from: """
			![Map](\(source) "Route")

			<img src="\(source)" alt="Plan">

			[Open](\(source))

			<a href="\(source)">Read</a>
			""", project: resources)
			try verify(html.components(separatedBy: encoded).count == 3, source)
			try verify(html.contains("Plan") && html.contains("Route") && !html.contains(root.path))
			try verify(resources.links.values.filter { $0 == source }.count == 2, source)
		}
		let fallback = MarkdownRenderer.html(from: """
		![Missing](missing.svg)
		![Danger](../../map.svg "tactile")
		[Here](#here) [Online](https://example.com) [Bad](javascript:alert)
		""", project: resources)
		try verify(fallback.contains("Image unavailable. Missing") && fallback.contains("Tactile graphic unavailable. Danger"))
		try verify(fallback.contains("#here") && fallback.contains("https://example.com") && !fallback.contains("javascript:"))
		try verify(resources.needsAccess == nil)
		folders.remove(inner)
		folders.remove(outer)
		let store = DocumentStore(storage: DocumentStorage(root: root.appendingPathComponent("Library")), defaults: defaults)
		let session = try store.editorSessions.openExternal(page)
		let render = session.render
		defer { render.closePreview() }
		var requests = 0
		var choice = RenderSession.AccessChoice.skip
		render.requestAccess = { _ in
			requests += 1
			if choice == .retry {
				guard (try? await folders.add(site)) != nil else { return .cancel }
				choice = .cancel
				return .retry
			}
			return choice
		}
		render.render(session, settings: settings, fontSize: 16)
		try await wait { render.page != nil }
		try verify(requests == 1 && render.page?.html.contains("Image unavailable. Route") == true)
		let first = render.page?.id
		choice = .cancel
		render.render(session, settings: settings, fontSize: 16)
		try await wait { requests == 2 && !render.requestingAccess }
		try verify(first == render.page?.id)
		choice = .retry
		render.render(session, settings: settings, fontSize: 16)
		try await wait { render.page?.html.contains(encoded) == true }
		guard let selected = folders.folders.first(where: { $0.path == site.path }) else { throw CheckFailure() }
		folders.remove(selected.id)
		render.scheduleUpdate(session)
		try await wait { render.page?.live == true }
		try verify(requests == 3 && render.page?.html.contains(encoded) == false)
		// One broad grant covers the document and multiple sites.
		let broad = try await folders.add(root)
		render.scheduleUpdate(session)
		let previous = render.page?.id
		try await wait { render.page?.id != previous }
		try verify(render.page?.html.contains(encoded) == false)
		try settings.websiteRoots.set(site, for: page)
		try verify(AppSettings(defaults: defaults).websiteRoots.root(for: page)?.path == site.path)
		try verify(settings.websiteRoots.root(for: other) == nil)
		try verify(folders.folders.count == 1)
		render.scheduleUpdate(session)
		try await wait { render.page?.html.contains(encoded) == true }
		try verify(requests == 3)
		try settings.websiteRoots.set(docs, for: page)
		try verify(settings.websiteRoots.root(for: page)?.path == docs.path)
		render.scheduleUpdate(session)
		try await wait { render.page?.html.contains(encoded) == false }
		do {
			try settings.websiteRoots.set(docs, for: other)
			throw CheckFailure()
		} catch ProjectFolder.Failure.unrelated {}
		let sibling = site.appendingPathComponent("Second Site", isDirectory: true)
		try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
		let siblingPage = sibling.appendingPathComponent("Index.md")
		try Data("Sibling".utf8).write(to: siblingPage)
		try settings.websiteRoots.set(sibling, for: siblingPage)
		try settings.websiteRoots.set(site, for: page)
		let reopened = AppSettings(defaults: defaults)
		try verify(reopened.websiteRoots.root(for: page)?.path == site.path)
		try verify(reopened.websiteRoots.root(for: siblingPage)?.path == sibling.path)
		render.scheduleUpdate(session)
		try await wait { render.page?.html.contains(encoded) == true }
		folders.remove(broad)
		let denied = ProjectRenderResources(document: page, folders: [], websiteRoot: site)
		try verify(denied.image("/map.svg", budget: .init()) == nil && denied.needsAccess == "/map.svg")
		print("Independent website roots, nested sites, relaunch, live updates and access boundaries passed")
		let linked = root.appendingPathComponent("Chapter.md")
		let original = Data("Chapter".utf8)
		try original.write(to: linked)
		let chapter = try store.editorSessions.openExternal(ExternalMarkdownDocument(linked, fromProject: true))
		chapter.buffer.readText = { "Modified" }
		chapter.buffer.dirty = true
		try verify(!chapter.save() && chapter.buffer.dirty)
		try verify(try Data(contentsOf: linked) == original)
		let grant = try await folders.add(root)
		try verify(chapter.save(using: folders.writeAccess(for: linked)))
		try verify(try Data(contentsOf: linked) == Data("Modified".utf8))
		folders.remove(grant)
		chapter.buffer.dirty = true
		chapter.buffer.readText = { "After removal" }
		try verify(!chapter.save(using: folders.writeAccess(for: linked)) && chapter.buffer.dirty)
		try verify(try Data(contentsOf: linked) == Data("Modified".utf8))
		print("Project image paths, HTML links, fallbacks, permission choices, live removal and linked file protection passed")
	}

	private static func wait(_ condition: () -> Bool) async throws {
		for _ in 0..<200 {
			if condition() { return }
			try await Task.sleep(for: .milliseconds(20))
		}
		throw CheckFailure()
	}
}
