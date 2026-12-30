import Foundation

enum CompilationDocumentChecks {
	@MainActor static func run(root: URL) async throws {
		func source(_ name: String, _ text: String, language: String = "en") -> CompilationSource {
			CompilationSource(sourceURL: root.appendingPathComponent(name + ".md"), markdown: text,
							language: language, libraryRoot: root)
		}
		let first = source("Opening", """
		# Introduction

		[Next](Chapter%20Two.md) [Topic](Chapter%20Two.md#heading-1)

		> ## Quote
		>
		> [Topic](Chapter%20Two.md#heading-1)

		- List
			- [Back](#heading-1)

		First[^same] and again[^same].

		[^same]: First definition
		""")
		let second = source("Chapter Two", """
		## Topic

		| Link | Destination |
		| --- | --- |
		| [Start](Opening.md#heading-1) | [Here](#heading-1) |

		##### Five

		###### Six

		Second[^same].

		[^same]: Second definition
		""", language: "es-MX")
		let third = source("Final", """
		# End

		[Web](https://example.org) [Email](mailto:reader@example.org) [Call](tel:123)
		""", language: "de-CH")
		for preserve in [false, true] {
			let (doc, temporary) = try await CompilationDocument.withPreparedDocument(title: "Book",
				sources: [first, second, third], options: .init(preservesHeadings: preserve)) { ($0, $1) }
			try verify(!FileManager.default.fileExists(atPath: temporary.path))
			let sections = doc.compilationSections
			try verify(sections.map(\.title) == ["Introduction", "Chapter Two", "End"])
			try verify(sections.map(\.language) == ["en", "es-MX", "de-CH"])
			try verify(sections.map(\.start) == [0, sections[0].end, sections[1].end])
			try verify(sections.last?.end == doc.blocks.count)
			let headings = doc.headings()
			try verify(headings.map(\.level) == (preserve ? [1,2,2,1,2,5,6,2,1] : [1,2,2,2,3,6,6,3,2]),
						"Unexpected levels \(headings.map(\.level))")
			let toc = ExportTableOfContents.html(headings)
			let markdown = CompilationMarkdownWriter.write(doc)
			try verify(toc.contains("<summary>Table of Contents</summary>\n\t<h2>Table of Contents</h2>"))
			for heading in headings {
				try verify(toc.contains("href=\"#\(heading.identifier)\""))
				try verify(markdown.components(separatedBy: "id=\"\(heading.identifier)\"").count == 2)
			}
			for value in ["[Next](<#document-2>)", "[Topic](<#heading-5>)", "[Back](<#heading-1>)",
						"[Start](<#heading-1>)", "[Here](<#heading-5>)", "<https://example.org>",
						"<mailto:reader@example.org>", "<tel:123>"] {
				try verify(markdown.contains(value), "Missing \(value) in \(markdown)")
			}
			try verify(markdown.components(separatedBy: "[Topic](<#heading-5>)").count == 3)
			try verify(doc.footnoteCount == 2 && FootnoteMark.referenceCounts(in: doc) == [1: 2, 2: 1])
			try verify(markdown.contains("[^doc1-same]: First definition"))
			try verify(markdown.contains("[^doc2-same]: Second definition"))
			try verify(markdown.components(separatedBy: "[^doc1-same]").count == 4)
			let returns = doc.blocks.compactMap { block -> [String]? in
				guard case .paragraph(let content) = block, case .footnote(let mark) = content.last,
					mark.kind == .returns else { return nil }
				return mark.returnLinks.map(\.target)
			}
			try verify(returns == [["footnote-1-ref-1", "footnote-1-ref-2"], ["footnote-2-ref-1"]])
		}

		let extraTitles = try await CompilationDocument.withPreparedDocument(title: "Book",
			sources: [source("Opening", "# Title\n\n## Introduction\n\n# Another\n\n###### Six"),
				source("Follow", "## Topic\n\n##### Five\n\n###### Six")]) { doc, _ in doc }
		try verify(extraTitles.headings().map(\.level) == [1, 2, 2, 6, 2, 3, 6, 6])

		let html = "<div><h1 id=\"title\">Book</h1><h2>Details</h2><a href=\"#title\">Title</a></div>"
		let mixed = try await CompilationDocument.withPreparedDocument(title: "HTML",
			sources: [source("One", html), source("Two", html + "\n\n## More\n\n[Jump](#heading-3)")],
			options: .init(preservesHeadings: false, preservingHTML: true)) { doc, _ in doc }
		let text = CompilationMarkdownWriter.write(mixed)
		try verify(mixed.headings().map(\.level) == [1, 2, 2, 3, 3], text)
		for index in 1...2 {
			try verify(text.contains("id=\"doc\(index)-title\"") && text.contains("href=\"#doc\(index)-title\""), text)
		}
		for index in 1...5 {
			try verify(text.components(separatedBy: "id=\"heading-\(index)\"").count == 2, text)
		}
		try verify(text.contains("[Jump](<#heading-5>)"))
		print("Compilation titles, sections, navigation, tables, mixed headings and footnote return links passed")
	}
}
