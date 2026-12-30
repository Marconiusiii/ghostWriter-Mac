import Foundation

enum ProjectExportChecks {
	static func run(root: URL) throws {
		let fm = FileManager.default
		let site = root.appendingPathComponent("Website", isDirectory: true)
		let docs = site.appendingPathComponent("Articles", isDirectory: true)
		let output = root.appendingPathComponent("Output", isDirectory: true)
		for directory in [docs, output] { try fm.createDirectory(at: directory, withIntermediateDirectories: true) }
		let source = docs.appendingPathComponent("Story.md")
		let image = site.appendingPathComponent("route.svg")
		let second = docs.appendingPathComponent("Route.svg")
		let file = docs.appendingPathComponent("Café #1.md")
		let outside = root.appendingPathComponent("Other.txt")
		let target = output.appendingPathComponent("My #1.html")
		let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0L1 1"/></svg>"#.utf8)
		let otherSVG = Data(#"<svg xmlns="http://www.w3.org/2000/svg"><circle r="4"/></svg>"#.utf8)
		let linked = Data("[Additional](unrequested.pdf)".utf8)
		let original = Data("On disk".utf8)
		try original.write(to: source)
		try svg.write(to: image)
		try otherSVG.write(to: second)
		try linked.write(to: file)
		try Data("Outside".utf8).write(to: outside)
		let project = ProjectResourceResolver.Project(document: source, folders: [try ProjectFolder(root)], websiteRoot: site)
		let markdown = """
		![Map](/route.svg "tactile")

		![Plan](Route.svg "Directions")

		<img src="../route.svg" alt="Overview" title="Trip">

		[Chapter](Caf%C3%A9%20%231.md#part)

		<a href="\(file.absoluteString)">Read</a>

		[Web](https://example.org) [Here](#here) [Mail](mailto:writer@example.org) [Call](tel:123) [SMS](sms:123)

		![Remote](https://example.org/photo.png)
		"""
		var request = DocumentExporter()
		request.format = .html
		func prepare(_ text: String, _ context: ProjectResourceResolver.Project? = nil) throws -> ExportResourceWriter {
			try request.prepare(source: source, to: target, language: "en", snapshot: Data(text.utf8), project: context ?? project)
		}
		func html(_ plan: ExportResourceWriter) -> String { String(decoding: plan.data, as: UTF8.self) }
		try verify(request.localImages == .embed && !request.includesLinkedFiles)
		let complete = try prepare(markdown)
		try verify(!complete.review.required && complete.folder == nil)
		try verify(html(complete).components(separatedBy: svg.base64EncodedString()).count == 3)
		try verify(html(complete).contains(otherSVG.base64EncodedString()))
		try verify(html(complete).contains("Tactile graphic: Map") && html(complete).contains("title=\"Directions\""))
		try verify(html(complete).contains("alt=\"Overview\"") && html(complete).contains("title=\"Trip\""))
		try verify(html(complete).contains(file.absoluteString))
		var clipboard = request
		clipboard.htmlDestination = .clipboard
		let embedded = try clipboard.prepareClipboard(source: source, language: "en", snapshot: Data(markdown.utf8), project: project)
		try verify(embedded.data == complete.data && !embedded.review.required)
		let unresolved = try clipboard.prepareClipboard(source: source, language: "en",
			snapshot: Data("![Missing](never-existed.png)".utf8), project: project)
		try verify(unresolved.review.missingImages.contains("never-existed.png"))
		try complete.write()
		request.output = .contentOnly
		try verify(request.localImages == .preserve)
		let denied = ProjectResourceResolver.Project(document: source, folders: [], websiteRoot: site)
		let references = try prepare(markdown + "\n\n![Local](\(image.absoluteString))\n\n![Path](\(image.path))", denied)
		try verify(!references.review.required && references.folder == nil)
		for value in ["/route.svg", "Route.svg", "../route.svg", image.absoluteString, image.path, file.absoluteString] {
			try verify(html(references).contains(value), value)
		}
		try verify(!html(references).contains("data:image") && !html(references).contains("<html"))
		request.localImages = .copy
		request.includesLinkedFiles = true
		clipboard = request
		clipboard.htmlDestination = .clipboard
		try verify(clipboard.localImages == .preserve && !clipboard.includesLinkedFiles)
		let preserved = try clipboard.prepareClipboard(source: source, language: "en", snapshot: Data(markdown.utf8), project: denied)
		try verify(!preserved.review.required && !String(decoding: preserved.data, as: UTF8.self).contains("data:image"))
		clipboard.htmlDestination = .file
		try verify(clipboard.localImages == .copy && clipboard.includesLinkedFiles)
		let copy = try prepare(markdown)
		try verify(!copy.review.required && copy.copies.count == 3)
		let result = html(copy)
		for value in ["My%20%231%20Files/route.svg", "Route%202.svg", "Caf%C3%A9%20%231.md#part",
						"mailto:writer@example.org", "tel:123", "sms:123", "#here", "https://example.org/photo.png"] {
			try verify(result.contains(value), value + "\n" + result)
		}
		try verify(!result.contains("ghostwriter-project:") && !result.contains(root.path))
		try copy.write()
		guard let folder = copy.folder else { throw CheckFailure() }
		try verify(try fm.contentsOfDirectory(atPath: folder.path).count == 3)
		try verify(try Data(contentsOf: folder.appendingPathComponent("route.svg")) == svg)
		try verify(try Data(contentsOf: folder.appendingPathComponent("Route 2.svg")) == otherSVG)
		try verify(try Data(contentsOf: folder.appendingPathComponent("Café #1.md")) == linked)
		let repeated = try prepare(markdown)
		try verify(repeated.folder != folder)
		try repeated.write()
		try verify(try Data(contentsOf: target) == repeated.data)
		try verify(try Data(contentsOf: folder.appendingPathComponent("route.svg")) == svg)
		do {
			_ = try prepare("[Previous export](\(target.absoluteString))")
			throw CheckFailure()
		} catch DocumentExporter.Failure.sameFile {}
		let conflict = try prepare(markdown)
		guard let reserved = conflict.folder else { throw CheckFailure() }
		try fm.createDirectory(at: reserved, withIntermediateDirectories: false)
		let marker = reserved.appendingPathComponent("Keep.txt")
		try original.write(to: marker)
		do {
			try conflict.write()
			throw CheckFailure()
		} catch DocumentExporter.Failure.write {}
		try verify(try Data(contentsOf: marker) == original)
		try verify(try Data(contentsOf: target) == repeated.data)
		let needsAccess = try prepare(markdown, denied)
		try verify(needsAccess.review.needsAccess == source && needsAccess.folder == nil)
		let missing = try prepare("![Lost](missing.png) [Missing](missing.pdf) [Other](\(outside.absoluteString))")
		try verify(missing.review.missing == ["missing.png", "missing.pdf"] && missing.review.outside == [outside.path])
		try verify(!html(missing).contains("href=\"missing.pdf\"") && html(missing).contains("Image unavailable. Lost"))
		do {
			try missing.write()
			throw CheckFailure()
		} catch DocumentExporter.Failure.review {}
		try verify(try Data(contentsOf: target) == repeated.data)
		try missing.write(reviewed: true)
		try verify(try Data(contentsOf: target) == missing.data)
		let failed = try prepare(markdown)
		try fm.removeItem(at: file)
		do {
			try failed.write()
			throw CheckFailure()
		} catch DocumentExporter.Failure.unreadable {}
		try verify(try Data(contentsOf: target) == missing.data)
		try verify(failed.folder.map { !fm.fileExists(atPath: $0.path) } == true)
		try verify(try Data(contentsOf: source) == original)
		print("Portable HTML, project paths, image modes, linked files, review, collisions and rollback passed")
	}
}
