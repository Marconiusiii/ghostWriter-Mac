import Foundation

enum CompilationTextExportChecks {
	@MainActor static func chapters(in root: URL) throws -> [CompilationSource] {
		let files = FileManager.default
		let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
		return try ["First", "Second"].enumerated().map { index, name in
			let folder = root.appendingPathComponent(name, isDirectory: true)
			try files.createDirectory(at: folder, withIntermediateDirectories: true)
			let file = folder.appendingPathComponent("Chapter.md")
			// Distinct one-pixel PNGs make accidental substitutions detectable.
			let image = index == 0 ? png : Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=")!
			try image.write(to: folder.appendingPathComponent("cover.png"))
			try Data(name.utf8).write(to: folder.appendingPathComponent("notes file.pdf"))
			let link = index == 0 ? "[Next](../Second/Chapter.md#heading-1)" : "[Start](../First/Chapter.md)"
			let markdown = """
			# \(name)

			\(link) and [Website](https://example.org) with a note[^same].

			![\(name) cover](cover.png)

			[Notes](notes%20file.pdf#page=2)

			---

			"Quoted"...

			| Name | Item |
			| --- | --- |
			| \(name) | Item |

			[^same]: \(name) note
			"""
			try Data(markdown.utf8).write(to: file)
			return CompilationSource(sourceURL: file, markdown: markdown, language: index == 0 ? "en-CA" : "es-MX", libraryRoot: root)
		}
	}

	@MainActor static func run(root: URL) async throws {
		let files = FileManager.default
		let chapters = try chapters(in: root)
		let existing = root.appendingPathComponent("Book Files", isDirectory: true)
		try files.createDirectory(at: existing, withIntermediateDirectories: false)
		let old = existing.appendingPathComponent("cover.png")
		try Data("Keep".utf8).write(to: old)
		let target = root.appendingPathComponent("Book.md")
		let request = DocumentExporter()
		try await CompilationFileWriter.write(title: "Draft", sources: chapters, to: target,
											options: request, preservesHeadings: false)
		let markdown = try String(contentsOf: target, encoding: .utf8)
		for value in ["# First", "## Second", "[Next](<#heading-3>)", "[Start](<#document-1>)",
					"[^doc1-same]: First note", "[^doc2-same]: Second note", "| Name | Item |"] {
			try verify(markdown.contains(value), "Missing \(value) in \(markdown)")
		}
		try verify(!markdown.contains(root.path) && !markdown.contains("ghostWriter-Compilation-"))
		for (index, chapter) in chapters.enumerated() {
			let suffix = index == 0 ? "" : "-2"
			let image = "Book%20Files%202/cover\(suffix).png"
			let link = "Book%20Files%202/notes-file\(suffix).pdf"
			try verify(markdown.contains("(<\(image)>)") && markdown.contains("(<\(link)#page=2>)"), markdown)
			for (path, original) in [(image, "cover.png"), (link, "notes file.pdf")] {
				let copy = root.appendingPathComponent(path.removingPercentEncoding!)
				try verify(try Data(contentsOf: copy) == Data(contentsOf: chapter.sourceDirectory.appendingPathComponent(original)))
			}
		}
		try verify(try Data(contentsOf: old) == Data("Keep".utf8))
		var plain = DocumentExporter()
		plain.format = .plainText
		plain.usesSmartPunctuation = true
		plain.separator = .spacedAsterisks
		let txt = root.appendingPathComponent("Book.txt")
		try await CompilationFileWriter.write(title: "Draft", sources: chapters, to: txt, options: plain)
		let text = try String(contentsOf: txt, encoding: .utf8)
		for value in ["First\n=====", "Second\n======", "Next and Website (https://example.org)",
					"[Image: First cover]", "First note", "Second note", "* * *", "“Quoted”…"] {
			try verify(text.contains(value), "Missing \(value) in \(text)")
		}
		try verify(!text.contains("#heading-") && !text.contains("#document-") && !text.contains("[^"))
		try verify(!files.fileExists(atPath: root.appendingPathComponent("Book Files 3").path))

		do {
			try await CompilationFileWriter.write(title: "Book", sources: chapters, to: chapters[1].sourceURL, options: request)
			throw CheckFailure()
		} catch DocumentExporter.Failure.sameFile {}
		let bad = CompilationSource(sourceURL: chapters[1].sourceURL, markdown: "![Lost](lost.png)",
									language: "en", libraryRoot: root)
		do {
			try await CompilationFileWriter.write(title: "Book", sources: [chapters[0], bad], to: target, options: request)
			throw CheckFailure()
		} catch let error as CompilationResources.Failure {
			try verify(error.reference == "lost.png")
		}
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			try await CompilationFileWriter.write(title: "Draft", sources: chapters, to: target, options: request)
		}
		do {
			try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}
		try verify(try String(contentsOf: target, encoding: .utf8) == markdown)
		try verify(!files.fileExists(atPath: root.appendingPathComponent("Book Files 3").path))
		let blocked = root.appendingPathComponent("Blocked.md")
		try files.createDirectory(at: blocked, withIntermediateDirectories: false)
		do {
			try await CompilationFileWriter.write(title: "Book", sources: chapters, to: blocked, options: request)
			throw CheckFailure()
		} catch DocumentExporter.Failure.write {}
		try verify(!files.fileExists(atPath: root.appendingPathComponent("Blocked Files").path))
		for chapter in chapters {
			try verify(try String(contentsOf: chapter.sourceURL, encoding: .utf8) == chapter.markdown)
		}
		print("Compilation Markdown and Plain Text files, relative assets, collisions, cancellation and rollback passed")
	}
}
