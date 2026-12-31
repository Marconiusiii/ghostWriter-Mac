import Foundation

enum CompilationPowerPointExportChecks {
	@MainActor static func run(root: URL) async throws {
		let originals = try CompilationTextExportChecks.chapters(in: root)
		let sources = originals.enumerated().map { index, source in
			let name = index == 0 ? "First" : "Second"
			let link = index == 0 ? "[Next](../Second/Chapter.md#heading-2)" : "[Back](../First/Chapter.md)"
			let markdown = """
			# \(name) chapter about accessible publishing

			---

			Opening \(name)

			## Map \(name)

			\(link) and [Site](https://example.org)

			![\(name) cover](cover.png)

			---

			Notes \(name)

			## Data \(name)

			| Name | Item |
			| --- | --- |
			| \(name) | Entry |
			"""
			return CompilationSource(sourceURL: source.sourceURL, markdown: markdown,
				language: source.language, libraryRoot: root)
		}
		let target = root.appendingPathComponent("Book.pptx")
		var options = DocumentExporter()
		options.format = .powerPoint
		options.presentationStyle[color: .header] = "232456"
		for ordered in [sources, Array(sources.reversed())] {
			try await CompilationFileWriter.write(title: "Book", sources: ordered, to: target,
				options: options, preservesHeadings: false)
			let parts = try WordPackage.entries(from: Data(contentsOf: target), withPrefix: "")
			try PowerPointExportChecks.checkNotesMaster(parts, expected: true)
			for (path, bytes) in parts where path.hasSuffix(".xml") || path.hasSuffix(".rels") {
				let parser = XMLParser(data: bytes)
				parser.shouldProcessNamespaces = true
				parser.shouldResolveExternalEntities = false
				try verify(parser.parse() && parser.parserError == nil, path)
			}
			func xml(_ path: String) -> String { String(decoding: parts["ppt/" + path] ?? Data(), as: UTF8.self) }
			try verify(xml("theme/theme1.xml").contains("232456") && xml("slides/slide7.xml").isEmpty)
			for (index, source) in ordered.enumerated() {
				let first = 1 + index * 3
				let name = source == sources[0] ? "First" : "Second"
				let destination = (index == 0 ? 4 : 1) + (name == "First" ? 1 : 0)
				let map = xml("slides/slide\(first + 1).xml")
				let links = xml("slides/_rels/slide\(first + 1).xml.rels")
				try verify(xml("slides/slide\(first).xml").contains(name))
				try verify(xml("slides/_rels/slide\(first).xml.rels").contains("slideLayout1.xml"))
				try verify(map.contains("descr=\"\(name) cover\"") && map.contains(source.language))
				try verify(map.contains("ppaction://hlinksldjump") && links.contains("Target=\"slide\(destination).xml\""))
				try verify(links.contains("https://example.org") && !links.contains("#heading-"))
				try verify(xml("notesSlides/notesSlide\(first).xml").contains("Opening \(name)"))
				let notes = xml("notesSlides/notesSlide\(first + 1).xml")
				try verify(notes.contains("Notes \(name)") && notes.contains(source.language))
				try verify(xml("slides/slide\(first + 2).xml").contains("<a:tbl>"))
				try verify(try parts.values.contains(Data(contentsOf: source.sourceDirectory.appendingPathComponent("cover.png"))))
			}
		}
		let withoutNotes = sources.map { source in
			CompilationSource(sourceURL: source.sourceURL, markdown: "# Title\n\n## Slide\n\nBody",
				language: source.language, libraryRoot: root)
		}
		try await CompilationFileWriter.write(title: "Book", sources: withoutNotes, to: target, options: options)
		let parts = try WordPackage.entries(from: Data(contentsOf: target), withPrefix: "ppt/")
		try PowerPointExportChecks.checkNotesMaster(parts, expected: false)
		try await CompilationWordExportChecks.checkInterruptedExports(sources, target: target, request: options)
		print("Compilation PowerPoint order, slide links, languages, notes, tables, style, images and recovery passed")
	}
}
