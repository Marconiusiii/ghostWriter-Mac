import Foundation

enum CompilationWordExportChecks {
	@MainActor static func run(root: URL) async throws {
		let originals = try CompilationTextExportChecks.chapters(in: root)
		let chapters = originals.map { chapter in
			CompilationSource(sourceURL: chapter.sourceURL,
				markdown: "1. **First item**\n2. Next item\n\n" + chapter.markdown,
				language: chapter.language, libraryRoot: root)
		}
		let file = root.appendingPathComponent("Book.docx")
		var request = DocumentExporter()
		request.format = .word
		request.wordTheme = try WordExportTheme.decode(Data(#"{"version":1,"body":{"font":"Georgia","size":14}}"#.utf8))
		for pages in [true, false] {
			request.includesTableOfContents = pages
			try await CompilationFileWriter.write(title: "Book", sources: chapters, to: file,
				options: request, preservesHeadings: !pages, startsDocumentsOnNewPages: pages)
			let data = try Data(contentsOf: file)
			let parts = try WordPackage.entries(from: data, withPrefix: "")
			for (name, bytes) in parts where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
				_ = try WordXMLTreeParser.parse(bytes, partName: name)
			}
			let xml = try WordExportChecks.documentXML(data)
			try verify(xml.contains("<w:b/><w:lang w:val=\"es-MX\"/>"))
			for token in ["w:name=\"GWDocument1\"", "w:name=\"GWDocument2\"", "w:anchor=\"GWDocument1\"",
						"w:anchor=\"GWHeading2\"", "w:lang w:val=\"en-CA\"", "w:lang w:val=\"es-MX\"",
						"First cover", "Second cover", "w:tblHeader", "GWNoteRef1_1", "GWNoteRef2_1"] {
				try verify(xml.contains(token), "Missing DOCX content: \(token)")
			}
			try verify(xml.contains("<w:pageBreakBefore") == pages)
			try verify(xml.contains("GWContentsBody") == pages)
			try verify(xml.contains("w:pStyle w:val=\"Heading2\"") == pages)
			let numbers = Set(xml.matches(of: /<w:numId w:val="(\d+)"/).map { String($0.1) })
			try verify(numbers.count == 2, "Lists did not restart: \(numbers)")
			let bookmarks = xml.matches(of: /w:bookmarkStart [^>]*w:name="([^"]+)"/).map { String($0.1) }
			try verify(Set(bookmarks).count == bookmarks.count)
			for link in xml.matches(of: /w:anchor="([^"]+)"/) {
				try verify(bookmarks.contains(String(link.1)))
			}
			let notes = String(decoding: parts["word/footnotes.xml"] ?? Data(), as: UTF8.self)
			for token in ["First note", "Second note", "GWNoteBody1", "GWNoteBody2", "es-MX"] {
				try verify(notes.contains(token), "Missing footnote: \(token)")
			}
			let styles = String(decoding: parts["word/styles.xml"] ?? Data(), as: UTF8.self)
			try verify(styles.contains("Georgia") && styles.contains("HTMLPreformatted"))
			for source in chapters {
				try verify(try parts.values.contains(Data(contentsOf: source.sourceDirectory.appendingPathComponent("cover.png"))))
			}
			let imported = try WordprocessingMLReader.read(data: data, includeImages: true)
			let text = WordToMarkdownConverter.markdown(from: imported)
			try verify(text.contains("First") && text.contains("Second") && text.contains("First cover"))
		}
		let table = CompilationSource(sourceURL: originals[1].sourceURL,
			markdown: "| Key | Value |\n| --- | --- |\n| A | B |\n\n# Title", language: "es", libraryRoot: root)
		let opening = CompilationSource(sourceURL: originals[0].sourceURL,
			markdown: "---\n\n# Opening", language: "en", libraryRoot: root)
		try await CompilationFileWriter.write(title: "Tables", sources: [opening, table], to: file, options: request)
		let xml = try WordExportChecks.documentXML(Data(contentsOf: file))
		guard let marker = xml.range(of: "GWDocument2") else { throw CheckFailure() }
		try verify(xml[..<marker.lowerBound].contains("w:pageBreakBefore") && xml[marker.upperBound...].contains("<w:tbl>"))
		try await checkInterruptedExports(originals, target: file, request: request)
		print("Compilation Word page breaks, links, theme, tables, lists, images, languages, notes and import passed")
	}

	@MainActor static func checkInterruptedExports(_ sources: [CompilationSource], target: URL,
												request: DocumentExporter) async throws {
		let previous = try Data(contentsOf: target)
		let missing = CompilationSource(sourceURL: sources[1].sourceURL, markdown: "![Lost](lost.png)",
			language: "es", libraryRoot: sources[1].sourceDirectory)
		do {
			try await CompilationFileWriter.write(title: "Book", sources: [sources[0], missing], to: target, options: request)
			throw CheckFailure()
		} catch let error as CompilationResources.Failure {
			try verify(error.reference == "lost.png")
		}
		try verify(try Data(contentsOf: target) == previous)
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			try await CompilationFileWriter.write(title: "Book", sources: sources, to: target, options: request)
		}
		do {
			try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}
		try verify(try Data(contentsOf: target) == previous)
		try await CompilationFileWriter.write(title: "Book", sources: sources, to: target, options: request)
		try verify(try Data(contentsOf: target) != previous)
	}
}
