import Foundation

enum CompilationEPUBExportChecks {
	@MainActor static func run(root: URL) async throws {
		let sources = try CompilationTextExportChecks.chapters(in: root)
		let target = root.appendingPathComponent("Book.epub")
		let file = root.appendingPathComponent("Style.css")
		let custom = "h1 { color: teal; }"
		try Data(custom.utf8).write(to: file)
		var options = DocumentExporter()
		options.format = .epub
		options.includesLinkedFiles = true
		let styles: [DocumentStyle] = DocumentStyle.builtIns + [.custom(try CustomStylesheet(url: file)), .none]
		for style in styles {
			options.epubStyle = style
			try await CompilationFileWriter.write(title: "Book", sources: sources, to: target,
				options: options, preservesHeadings: false)
			let parts = try EPUBExportChecks.inspect(Data(contentsOf: target))
			func text(_ name: String) -> String { String(decoding: parts["OEBPS/" + name] ?? Data(), as: UTF8.self) }
			let body = text("content.xhtml")
			let nav = text("nav.xhtml")
			for token in ["epub:type=\"chapter\" id=\"document-1\"", "id=\"document-2\"", "lang=\"en-CA\"",
				"lang=\"es-MX\"", "<h2 id=\"heading-3\">Second</h2>", "href=\"#heading-3\"", "href=\"#document-1\"",
				"First note", "Second note", "alt=\"First cover\"", "alt=\"Second cover\"", "<table", "epub:type=\"endnotes\""] {
				try verify(body.contains(token), "Missing EPUB content: \(token)")
			}
			try verify(nav.contains("xml:lang=\"es-MX\"") && nav.contains("content.xhtml#heading-3"))
			for match in body.matches(of: /href="#([^"]+)"/) {
				try verify(body.contains("id=\"\(match.1)\""), "Missing anchor \(match.1)")
			}
			for (index, source) in sources.enumerated() {
				let suffix = index == 0 ? "" : "-2"
				let path = "Book-images/notes-file\(suffix).pdf"
				try verify(body.contains("href=\"\(path)#page=2\""), path)
				try verify(try parts["OEBPS/" + path] == Data(contentsOf: source.sourceDirectory.appendingPathComponent("notes file.pdf")))
				try verify(try parts.values.contains(Data(contentsOf: source.sourceDirectory.appendingPathComponent("cover.png"))))
			}
			let css = text("style.css")
			switch style {
			case .none: try verify(css.isEmpty && !body.contains("style.css"))
			case .theme(let theme): try BuiltInStylesheetChecks.checkCSS(css, theme: theme)
			case .standard: try verify(css.contains("line-height"))
			case .custom: try verify(css.contains(custom))
			case .ghostWriter: try verify(css.contains("--page-background"))
			}
			try verify(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Book Files").path))
		}
		try await CompilationWordExportChecks.checkInterruptedExports(sources, target: target, request: options)
		print("Compilation EPUB chapters, navigation, languages, links, notes, images, styles and recovery passed")
	}
}
