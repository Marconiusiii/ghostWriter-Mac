import AppKit

enum DocumentExportChecks {
	static func contents(of url: URL, format: DocumentExportFormat) throws -> String {
		switch format {
		case .word: try WordExportChecks.documentXML(Data(contentsOf: url))
		case .pdf: try TaggedPDFExportChecks.text(Data(contentsOf: url))
		case .powerPoint: try PowerPointExportChecks.content(Data(contentsOf: url))
		case .epub: try EPUBExportChecks.content(Data(contentsOf: url))
		case .eBraille:
			try EBrailleWriterChecks.content(Data(contentsOf: url))
		case .brf: try String(contentsOf: url, encoding: .ascii)
		case .markdown, .plainText, .html: try String(contentsOf: url, encoding: .utf8)
		}
	}

	static func run(root: URL) throws {
		let images = root.appendingPathComponent(".ghostwriter-assets-export", isDirectory: true)
		try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
		let svg = #"<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0L1 1"/></svg>"#
		try Data(svg.utf8).write(to: images.appendingPathComponent("map.svg"))
		let source = root.appendingPathComponent("A & B.md")
		let markdown = """
		# Café

		## Trip

		**Visit** [Paris](https://example.org) now.[^note]

		- [x] Pack

		> Safe travels

		| City | Days |
		| --- | --- |
		| Paris | 3 |

		---

		![A map](.ghostwriter-assets-export/map.svg)

		~~~swift
		let distance = 42
		~~~

		[^note]: Buy a ticket.
		"""
		let original = Data(("\u{feff}" + markdown.replacingOccurrences(of: "\n", with: "\r\n") + "  \r\n").utf8)
		try original.write(to: source)
		var request = DocumentExporter()
		func export(_ name: String) throws -> Data {
			let target = root.appendingPathComponent(name)
			try request.write(source: source, to: target, language: "fr_CA")
			return try Data(contentsOf: target)
		}
		try verify(DocumentExportFormat.allCases.map { $0.filename(for: "Trip.1") }
					== ["Trip.1.md", "Trip.1.txt", "Trip.1.html", "Trip.1.docx", "Trip.1.pptx", "Trip.1.pdf", "Trip.1.epub", "Trip.1.brf", "Trip.1.ebrl"])
		try verify(try export("Copy.md") == original)
		request.format = .plainText
		for separator in ThematicSeparator.allCases {
			request.separator = separator
			let text = String(decoding: try export("Copy.txt"), as: UTF8.self)
			try verify(!text.contains("**Visit**") && !text.contains("# Café") && !text.contains("[^note]"))
			for expected in ["Café", "Trip", "Visit Paris (https://example.org)", "Pack", "Safe travels",
							"City", "Days", "A map", "let distance = 42", "Buy a ticket."] {
				try verify(text.contains(expected), "Missing plain text: " + expected)
			}
			try verify(text.contains("\n\tlet distance = 42"))
			if let decoration = separator.text { try verify(text.contains("\n" + decoration + "\n")) }
		}

		request.format = .html
		for style in DocumentStyle.builtIns + [.none] {
			request.style = style
			let html = String(decoding: try export("Copy.html"), as: UTF8.self)
			if case .theme(let theme) = style {
				try BuiltInStylesheetChecks.checkCSS(html, theme: theme)
				var book = request
				book.format = .epub
				book.epubStyle = style
				let target = root.appendingPathComponent("Copy.epub")
				try book.write(source: source, to: target, language: "fr_CA")
				let parts = try EPUBExportChecks.inspect(Data(contentsOf: target))
				let css = String(decoding: parts["OEBPS/style.css"] ?? Data(), as: UTF8.self)
				try BuiltInStylesheetChecks.checkCSS(css, theme: theme)
				let body = String(decoding: parts["OEBPS/content.xhtml"] ?? Data(), as: UTF8.self)
				try verify(body.contains("href=\"style.css\"") && body.contains("<table") && body.contains("<h2"))
			}
			try verify(html.contains("<html lang=\"fr-CA\">") && html.contains("<meta charset=\"utf-8\">"))
			try verify(html.contains("<title>A &amp; B</title>") && html.contains("id=\"footnote-1\""))
			try verify(html.contains("data:image/svg+xml;base64,") && !html.contains(root.path))
			try verify(html.contains("<style>") == (style != .none))
			try verify(!html.contains("<details>"))
			try verify(html.contains("\n\t<head>\n\t\t<meta"))
			try verify(html.contains("\n\t<body>\n\t\t<main>\n\t\t\t<h1"))
			try verify(html.contains("\n\t\t\t<blockquote>\n\t\t\t\t<p>Safe travels</p>"))
			try verify(html.contains("\n\t\t\t\t<tbody>\n\t\t\t\t\t<tr>\n\t\t\t\t\t\t<td>Paris</td>"))
			try verify(html.contains("<strong>Visit</strong> <a href=\"https://example.org\">Paris</a> now."))
			if style != .none {
				try verify(html.contains("\n\t\t<style>\n\t\t\t"))
				try verify(html.contains("\n\t\t\t\t--text-color:"))
				try verify(html.contains("<table tabindex=\"0\">"))
			}
			for line in html.split(separator: "\n") {
				try verify(line.drop(while: { $0 == "\t" }).first != " ", "Space indentation: \(line.prefix(80))")
			}
		}

		let css = root.appendingPathComponent("Writing.css")
		try Data("p { color: red; }".utf8).write(to: css)
		request.style = .custom(try CustomStylesheet(url: css))
		request.includesTableOfContents = true
		let userCSS = "p {\n  color: navy;\n\tmargin: 0;\n}"
		try Data(userCSS.utf8).write(to: css)
		let complete = try export("Copy.html")
		let board = NSPasteboard.withUniqueName()
		defer { board.releaseGlobally() }
		func copyHTML() throws -> Data {
			var clipboard = request
			clipboard.htmlDestination = .clipboard
			let plan = try clipboard.prepareClipboard(source: source, language: "fr_CA")
			try verify(!plan.review.required)
			try HTMLClipboard.copy(plan.data, to: board)
			try verify(board.pasteboardItems?.count == 1 && board.string(forType: .html) == nil)
			return Data((board.string(forType: .string) ?? "").utf8)
		}
		try verify(try copyHTML() == complete)
		let html = String(decoding: complete, as: UTF8.self)
		try verify(html.contains("<style>\n" + userCSS + "\n\t\t</style>"))
		try checkContents(html, indent: "\t\t\t")
		try verify(html.contains("href=\"#heading-2\"") && html.contains("id=\"heading-2\""))
		try Data([0xff]).write(to: css)
		do {
			_ = try export("Copy.html")
			try verify(false, "Invalid stylesheet accepted")
		} catch CustomStylesheet.Failure.unreadable { }
		try verify(try Data(contentsOf: root.appendingPathComponent("Copy.html")) == complete)
		let unchanged = board.changeCount
		do {
			_ = try copyHTML()
			try verify(false, "Invalid stylesheet copied")
		} catch CustomStylesheet.Failure.unreadable { }
		do {
			try HTMLClipboard.copy(Data([0xff]), to: board)
			try verify(false, "Invalid text copied")
		} catch DocumentExporter.Failure.clipboard { }
		try verify(board.changeCount == unchanged)
		request.output = .contentOnly
		let fragment = String(decoding: try export("Fragment.html"), as: UTF8.self)
		try verify(!fragment.contains("<html") && !fragment.contains("<style>") && !fragment.contains("<head>"))
		try verify(fragment.contains(".ghostwriter-assets-export/map.svg") && !fragment.contains("data:image/svg+xml"))
		try verify(fragment.contains("Café") && fragment.hasPrefix("<h1"))
		try verify(try copyHTML() == Data(fragment.utf8))
		var unsaved = request
		unsaved.htmlDestination = .clipboard
		unsaved.includesTableOfContents = false
		let draft = try unsaved.prepareClipboard(source: nil, language: "en", snapshot: Data("**Draft**".utf8))
		try HTMLClipboard.copy(draft.data, to: board)
		try verify(board.string(forType: .string)?.contains("<strong>Draft</strong>") == true)
		unsaved.format = .word
		try verify(!unsaved.copyingHTML)
		try checkContents(fragment, indent: "")
		try checkWhitespace()
		do {
			try request.write(source: source, to: source, language: "")
			try verify(false, "Source overwrite accepted")
		} catch DocumentExporter.Failure.sameFile { }
		try verify(try Data(contentsOf: source) == original)
		print("Markdown, plain text separators, HTML, local images, stylesheet failure and source protection passed")
	}

	private static func checkContents(_ html: String, indent: String) throws {
		let title = String(localized: "Table of Contents")
		let child = "\n" + indent + "\t"
		let opening = indent + "<details>" + child + "<summary>\(title)</summary>"
			+ child + "<h2>\(title)</h2>" + child + "<ul>"
		try verify(html.contains(opening) && !html.contains("<summary><h2>"))
		try verify(html.contains(child + "\t<li><a href=\"#heading-2\">Trip</a></li>"))
	}

	private static func checkWhitespace() throws {
		let nested = "- Outer\n\t- Inner"
		let plain = PlainTextWriter.write(title: "", markdown: nested)
		try verify(plain.contains("- Outer\n\t- Inner"))
		let compiled = CompilationMarkdownWriter.write(MarkdownDocumentParser.parse(nested))
		try verify(compiled == nested + "\n")
		let code = "  first\n\tsecond\n\n    last"
		let markdown = "## Section\n\n### A & B\n\n" + nested + "\n\n~~~\n" + code + "\n~~~"
		let fragment = MarkdownRenderer.html(from: markdown, includesTableOfContents: true, export: .contentOnly)
		try verify(fragment.contains("<pre><code>" + code + "</code></pre>"))
		try verify(fragment.contains("\n\t<li>Outer\n\t\t<ul>\n\t\t\t<li>Inner</li>\n\t\t</ul>\n\t</li>"))
		try verify(fragment.contains("\n\t\t\t<ul>\n\t\t\t\t<li><a href=\"#heading-2\">A &amp; B</a></li>"))
		let authored = "<details><summary>More</summary><p>Keep  this</p></details>"
		try verify(MarkdownRenderer.html(from: authored, export: .contentOnly) == authored)
	}
}
