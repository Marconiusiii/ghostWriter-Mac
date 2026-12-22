import Foundation

enum EPUBExportChecks {
	static func content(_ data: Data) throws -> String {
		let parts = try WordPackage.entries(from: data, paths: ["OEBPS/content.xhtml"])
		return try string("content.xhtml", parts)
	}

	private static func string(_ name: String, _ parts: [String: Data]) throws -> String {
		guard let bytes = parts["OEBPS/" + name], let result = String(data: bytes, encoding: .utf8) else {
			print("Missing or unreadable EPUB resource \(name)")
			throw CheckFailure()
		}
		return result
	}

	private static func inspect(_ data: Data) throws -> [String: Data] {
		// The first local ZIP header has no compression or extra field before mimetype.
		try verify(data.prefix(4) == Data([80, 75, 3, 4]) && data.count >= 58)
		try verify(data[8] == 0 && data[9] == 0 && data[28] == 0 && data[29] == 0)
		try verify(data[30..<58] == Data("mimetypeapplication/epub+zip".utf8))
		let parts = try WordPackage.entries(from: data, withPrefix: "")
		try verify(parts["mimetype"] == Data("application/epub+zip".utf8))
		guard let container = parts["META-INF/container.xml"] else { throw CheckFailure() }
		try verify(String(decoding: container, as: UTF8.self).contains("full-path=\"OEBPS/content.opf\""))
		for (name, bytes) in parts where ["xml", "xhtml", "opf"].contains((name as NSString).pathExtension) {
			let parser = XMLParser(data: bytes)
			parser.shouldProcessNamespaces = true
			parser.shouldResolveExternalEntities = false
			try verify(parser.parse() && parser.parserError == nil, "\(name) \(String(describing: parser.parserError))")
		}
		let package = try string("content.opf", parts)
		let content = try string("content.xhtml", parts)
		let nav = try string("nav.xhtml", parts)
		try verify(package.contains("properties=\"nav\"") && package.contains("<itemref idref=\"content\"/>"))
		try verify(nav.contains("<nav epub:type=\"toc\"") && !nav.contains("role=") && !nav.contains("aria-"))
		for path in parts.keys where path.hasPrefix("OEBPS/") && path != "OEBPS/content.opf" {
			try verify(package.contains("href=\"\(path.dropFirst(6))\""), path)
		}
		for match in package.matches(of: /href="([^"]+)"/) {
			try verify(parts["OEBPS/" + match.1] != nil, String(match.1))
		}
		for match in nav.matches(of: /href="content.xhtml#([^"]+)"/) {
			try verify(content.contains("id=\"\(match.1)\""), String(match.1))
		}
		for match in content.matches(of: /src="([^"]+)"/) {
			try verify(parts["OEBPS/" + match.1] != nil, String(match.1))
		}
		return parts
	}

	static func run(root: URL) throws {
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let target = root.appendingPathComponent("Book.epub")
		var options = DocumentExporter()
		options.format = .epub
		func export(_ markdown: String, title: String = "Title & subtitle") throws -> [String: Data] {
			try options.write(source: nil, to: target, language: "fr_CA", snapshot: Data(markdown.utf8), title: title)
			return try inspect(Data(contentsOf: target))
		}

		let sample = """
		Introductory text.

		# Café

		### Arrival

		1. First
			- [x] Confirm

		| City | Stop |
		| --- | --- |
		| 東京 | East |

		> Read [directions](https://example.org) now.[^map]

		---

		~~~swift
		if a < b && b > 0 {
			act()
		}
		~~~

		<h2 id="route">Route &amp; map</h2>

		[Return](#route) here.[^map]

		[^map]: Map.
		"""
		let parts = try export(sample)
		let chapter = try string("content.xhtml", parts)
		let package = try string("content.opf", parts)
		let nav = try string("nav.xhtml", parts)
		let css = try string("style.css", parts)
		try verify(css.contains("margin: 0 5%") && css.contains(HTMLTemplate.noteLinkStyles))
		try verify(package.contains("<dc:title>Title &amp; subtitle</dc:title>") && package.contains("<dc:language>fr-CA</dc:language>"))
		try verify(chapter.contains("xml:lang=\"fr-CA\"") && nav.contains("lang=\"fr-CA\""))
		try verify(chapter.components(separatedBy: "<h1 ").count == 2 && chapter.contains("heading-1\">Café"))
		try verify(chapter.contains("Introductory text.</p>\n\t\t<h1"))
		for token in ["<blockquote>", "<ol>", "<ul>", "task-state", "<hr/>", "<th scope=\"col\"", "東京",
			"<pre><code", "\n\tact()", "href=\"https://example.org\"", "href=\"#route\"", "epub:type=\"noteref\"",
			"epub:type=\"endnotes\"", "id=\"footnote-1\"", "href=\"#footnote-1-ref-1\"", "href=\"#footnote-1-ref-2\""] {
			try verify(chapter.contains(token), token)
		}
		try verify(nav.contains("#heading-3\">Route &amp; map") && nav.contains("#heading-2\">Arrival"))
		let inserted = try export("## Chapter\n\n#### Detail")
		try verify(try string("content.xhtml", inserted).contains("<h1 id=\"heading-1\">Title &amp; subtitle</h1>"))
		try verify(try string("nav.xhtml", inserted).contains("#heading-3\">Detail"))
		try verify(try string("nav.xhtml", export("")).contains("href=\"content.xhtml\""))
		options.epubStyle = .ghostWriter
		try verify(try string("style.css", export("Text")).contains("--page-background"))
		options.epubStyle = .none
		let plain = try export("First[^a].\n\n[^a]: Note.")
		try verify(plain["OEBPS/style.css"] == nil)
		let unstyled = try string("content.xhtml", plain)
		try verify(!unstyled.contains("style.css") && unstyled.contains("Return to "))
		let file = root.appendingPathComponent("Test.css")
		let custom = "h1 { color: teal; }"
		try Data(custom.utf8).write(to: file)
		options.epubStyle = .custom(try CustomStylesheet(url: file))
		let customBook = try export("Custom")
		try verify(try string("style.css", customBook).contains(custom))
		try FileManager.default.removeItem(at: file)
		let before = try Data(contentsOf: target)
		do {
			_ = try export("Missing")
			throw CheckFailure()
		} catch is CustomStylesheet.Failure {}
		try verify(try Data(contentsOf: target) == before)
		try checkImages(root: root, target: target)
		print("EPUB packaging, XHTML, navigation, metadata, footnotes, styles, embedded images and recovery passed")
	}

	private static func checkImages(root: URL, target: URL) throws {
		let source = root.appendingPathComponent("Story.md")
		let image = root.appendingPathComponent("map.png")
		let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
		try png.write(to: image)
		try Data("Original".utf8).write(to: source)
		let project = ProjectResourceResolver.Project(document: source, folders: [try ProjectFolder(root)], websiteRoot: root)
		var options = DocumentExporter()
		options.format = .epub
		func prepare(_ text: String, project: ProjectResourceResolver.Project?) throws -> ExportResourceWriter {
			try options.prepare(source: source, to: target, language: "en", snapshot: Data(text.utf8), project: project)
		}
		let sample = """
		![Map][route]

		![](\(image.absoluteString))

		<img src="/map.png" alt="Plan"/>

		[route]: map.png
		"""
		let plan = try prepare(sample, project: project)
		try verify(!plan.review.required && plan.folder == nil, "\(plan.review)")
		let parts = try inspect(plan.data)
		try verify(parts.values.filter { $0 == png }.count == 1)
		let chapter = try string("content.xhtml", parts)
		try verify(chapter.components(separatedBy: "<img ").count == 4 && chapter.contains("alt=\"\""), chapter)
		try verify(!chapter.contains(root.path))
		let package = try string("content.opf", parts)
		try verify(package.contains("schema:accessMode\">visual") && package.contains(">alternativeText</meta>"))
		let companion = root.appendingPathComponent("Story-images", isDirectory: true)
		try FileManager.default.createDirectory(at: companion, withIntermediateDirectories: false)
		let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><circle r="5"/></svg>"#.utf8)
		try svg.write(to: companion.appendingPathComponent("art.svg"))
		try DocumentAssetNaming.record(["art.svg"]).write(to: companion.appendingPathComponent(DocumentAssetNaming.marker))
		let library = try prepare(#"<figure><img src="Story-images/art.svg" alt=""/></figure>"#, project: nil)
		let libraryParts = try inspect(library.data)
		try verify(!library.review.required && libraryParts.values.contains(svg))
		try verify(try string("content.xhtml", libraryParts).contains("alt=\"\""))
		try verify(try !string("content.opf", libraryParts).contains(">alternativeText</meta>"))
		let missing = "![Map](map.png)\n\n![Remote](https://example.org/remote.png)"
		let denied = try prepare(missing, project: nil)
		try verify(denied.review.missingImages == ["map.png"])
		let recovered = try DocumentAssets.$selected.withValue(["map.png": .init(data: png, mediaType: "image/png", fileName: "map.png")]) {
			try prepare(missing, project: nil)
		}
		try verify(!recovered.review.required)
		try verify(try inspect(recovered.data).values.contains(png))
		try verify(try Data(contentsOf: source) == Data("Original".utf8))
	}
}
