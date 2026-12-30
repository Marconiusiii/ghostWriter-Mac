import AppKit

enum CompilationHTMLExportChecks {
	@MainActor static func run(root: URL) async throws {
		let chapters = try CompilationTextExportChecks.chapters(in: root)
		let css = root.appendingPathComponent("Book.css")
		let custom = "body {\n\tcolor: navy;\n}"
		try Data(custom.utf8).write(to: css)
		let target = root.appendingPathComponent("Book.html")
		var request = DocumentExporter()
		request.format = .html
		let board = NSPasteboard.withUniqueName()
		defer { board.releaseGlobally() }
		func compareClipboard(_ options: DocumentExporter, title: String, html: String) async throws {
			var clipboard = options
			clipboard.htmlDestination = .clipboard
			let data = try await CompilationFileWriter.clipboardHTML(title: title, sources: chapters,
				options: clipboard, preservesHeadings: false)
			try HTMLClipboard.copy(data, to: board)
			try verify(Data((board.string(forType: .string) ?? "").utf8) == Data(html.utf8))
		}
		request.includesTableOfContents = true
		for style in DocumentStyle.builtIns + [.none, .custom(try CustomStylesheet(url: css))] {
			request.style = style
			try await CompilationFileWriter.write(title: "A & B", sources: chapters, to: target,
												options: request, preservesHeadings: false)
			let html = try String(contentsOf: target, encoding: .utf8)
			try await compareClipboard(request, title: "A & B", html: html)
			if case .theme(let theme) = style { try BuiltInStylesheetChecks.checkCSS(html, theme: theme) }
			try verify(html.components(separatedBy: "<main>").count == 2)
			try verify(html.contains("<style>") == (style != .none))
			try verify(html.contains(custom) == (style.choice == .custom))
			for token in ["<html lang=\"en-CA\">", "<title>A &amp; B</title>",
						"<section id=\"document-1\" lang=\"en-CA\">", "<section id=\"document-2\" lang=\"es-MX\">",
						"<summary>Table of Contents</summary>\n\t\t\t\t\t<h2>Table of Contents</h2>",
						"<h2 id=\"heading-3\">Second</h2>", "href=\"#heading-3\"", "href=\"#document-1\"",
						"href=\"#footnote-1\"", "href=\"#footnote-2-ref-1\"", "alt=\"First cover\"",
						"<th scope=\"col\">Name</th>", "href=\"https://example.org\""] {
				try verify(html.contains(token), "Missing HTML: \(token)")
			}
			for match in html.matches(of: /href="#([^"]+)"/) {
				let targetID = "id=\"\(match.1)\""
				try verify(html.components(separatedBy: targetID).count == 2, "Invalid target \(targetID)")
			}
			for chapter in chapters {
				let data = try Data(contentsOf: chapter.sourceDirectory.appendingPathComponent("cover.png"))
				try verify(html.contains("src=\"data:image/png;base64,\(data.base64EncodedString())\""))
			}
			try verify(!html.contains(root.path) && !html.contains("ghostWriter-Compilation-"))
			for line in html.split(separator: "\n") {
				try verify(line.drop(while: { $0 == "\t" }).first != " ", "Unexpected indentation: \(line.prefix(70))")
			}
		}
		try verify(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Book Files").path))
		request.output = .contentOnly
		request.includesTableOfContents = false
		try await CompilationFileWriter.write(title: "Book", sources: chapters, to: target, options: request)
		let fragment = try String(contentsOf: target, encoding: .utf8)
		try await compareClipboard(request, title: "Book", html: fragment)
		try verify(fragment.hasPrefix("<section") && fragment.contains("lang=\"es-MX\""))
		try verify(!fragment.contains("<html") && !fragment.contains("<style") && !fragment.contains("<details>"))
		try verify(fragment.contains("src=\"cover.png\"") && fragment.contains("href=\"notes%20file.pdf#page=2\""))
		request.output = .completeDocument
		request.localImages = .copy
		request.includesLinkedFiles = true
		try await CompilationFileWriter.write(title: "Book", sources: chapters, to: target, options: request)
		let copied = try String(contentsOf: target, encoding: .utf8)
		for (index, source) in chapters.enumerated() {
			let suffix = index == 0 ? "" : "-2"
			for (name, original) in [("cover\(suffix).png", "cover.png"), ("notes-file\(suffix).pdf", "notes file.pdf")] {
				let path = "Book%20Files/" + name
				try verify(copied.contains(original == "cover.png" ? "src=\"\(path)\"" : "href=\"\(path)#page=2\""))
				let file = root.appendingPathComponent("Book Files").appendingPathComponent(name)
				try verify(try Data(contentsOf: file) == Data(contentsOf: source.sourceDirectory.appendingPathComponent(original)))
			}
		}
		let invalid = CompilationSource(sourceURL: root.appendingPathComponent("Invalid.md"),
			markdown: "![Broken](broken.png)", language: "en", libraryRoot: root)
		try Data("Invalid image data".utf8).write(to: root.appendingPathComponent("broken.png"))
		do {
			try await CompilationFileWriter.write(title: "Book", sources: [chapters[0], invalid], to: target, options: request)
			throw CheckFailure()
		} catch let failure as CompilationResources.Failure {
			try verify(failure.reference == "broken.png" && failure.document == "Invalid.md")
		}
		try verify(try String(contentsOf: target, encoding: .utf8) == copied)
		try verify(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Book Files 2").path))
		print("Compilation HTML chapters, languages, styles, fragments, navigation, embedded and copied files passed")
	}
}
