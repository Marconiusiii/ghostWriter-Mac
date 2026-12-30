import Foundation

enum CompilationEBrailleExportChecks {
	@MainActor static func run(root: URL) async throws {
		let chapters = try CompilationTextExportChecks.chapters(in: root)
		let target = root.appendingPathComponent("Book.ebrl")
		var options = DocumentExporter()
		options.format = .eBraille
		options.eBraille = EBrailleWriterChecks.publication
		options.includesLinkedFiles = true
		for grade in BrailleGrade.allCases {
			let passage = EBrailleValidationChecks.samplePassage(grade)
			let repeated = Array(repeating: passage, count: 10).joined(separator: " ")
			let first = """
			# Atlas

			## Coast

			### North

			#### River

			##### Port

			###### Bay

			\(passage)

			\(repeated)

			1. \(repeated)
				- \(repeated)

			> \(passage)

			~~~
			code
			~~~

			[Next](../Second/Chapter.md#heading-1) [Notes](notes%20file.pdf) [^same]

			![Route](cover.png "tactile")

			[^same]: First note.
			"""
			let second = """
			# South

			[Back](../First/Chapter.md) [Notes](notes%20file.pdf) [^same]

			![Road](cover.png)

			| City | Distance |
			| --- | --- |
			| Paris | 12 |

			[^same]: Second note.
			"""
			let sources = zip(chapters, [first, second]).map { chapter, text in
				CompilationSource(sourceURL: chapter.sourceURL, markdown: text, language: chapter.language, libraryRoot: root)
			}
			options.eBraille.grade = grade
			let preserve = grade == .grade2
			try await CompilationFileWriter.write(title: "Book", sources: sources, to: target,
				options: options, preservesHeadings: preserve)
			let data = try Data(contentsOf: target)
			let parts = try WordPackage.entries(from: data, withPrefix: "")
			func text(_ path: String) -> String { String(decoding: parts[path] ?? Data(), as: UTF8.self) }
			let html = text("content.xhtml")
			let package = text("package.opf")
			let nav = text("index.html")
			let tag = BrailleLanguageTag.brailleTag(from: grade.languageTag, regionFrom: sources[0].language)
			for value in ["xml:lang=\"en-CA\"", "<dc:language>\(tag)</dc:language>", "A &amp; B", "C &lt;D&gt;", "2024-02-29"] {
				try verify(package.contains(value), value)
			}
			for value in ["id=\"document-1\"", "id=\"document-2\"", "href=\"#heading-8\"", "href=\"#document-1\"",
				"<h\(preserve ? 1 : 2) id=\"heading-8\"", "tactile-graphic", "<table>"] {
				try verify(html.contains(value), value)
			}
			try verify(html.matches(of: /href="#([^"]+)"/).count == 6)
			for link in html.matches(of: /href="#([^"]+)"/) {
				try verify(html.contains("id=\"\(link.1)\""), String(link.1))
			}
			try verify(nav.contains("content.xhtml#heading-8") && !html.contains("notes-file"))
			for (index, chapter) in chapters.enumerated() {
				let name = "Book-images/notes-file\(index == 0 ? "" : "-2").pdf"
				try verify(package.contains("href=\"\(name)\"") && !package.contains("fallback="))
				try verify(try parts[name] == Data(contentsOf: chapter.sourceDirectory.appendingPathComponent("notes file.pdf")))
				try verify(try parts.values.contains(Data(contentsOf: chapter.sourceDirectory.appendingPathComponent("cover.png"))))
			}
			try await EBrailleValidationChecks.validate(target, grade: grade, passage: passage, repeated: repeated)
			print("Verified compilation \(grade.tableName) back-translation and 20/32/40/80-cell layouts")
		}
		let before = try Data(contentsOf: target)
		let missingAlt = CompilationSource(sourceURL: chapters[0].sourceURL,
			markdown: "![](cover.png \"tactile\")", language: "en", libraryRoot: root)
		do {
			try await CompilationFileWriter.write(title: "Book", sources: [missingAlt], to: target, options: options)
			throw CheckFailure()
		} catch EBrailleExportError.tactileGraphicNeedsDescription {}
		try verify(try Data(contentsOf: target) == before)
		try await CompilationWordExportChecks.checkInterruptedExports(chapters, target: target, request: options)
		print("Compilation eBraille chapters, navigation, graphics, metadata, links and recovery passed")
	}
}
