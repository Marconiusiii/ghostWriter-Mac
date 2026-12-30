import Foundation

enum WordExportChecks {
	static func documentXML(_ data: Data) throws -> String {
		guard let xml = try WordPackage.entries(from: data, paths: ["word/document.xml"])["word/document.xml"] else {
			throw CheckFailure()
		}
		return String(decoding: xml, as: UTF8.self)
	}

	static func run(root: URL) throws {
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let file = root.appendingPathComponent("Trip.md")
		let target = root.appendingPathComponent("Trip.docx")
		let image = root.appendingPathComponent("map.png")
		let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
		try png.write(to: image)
		try Data("Saved".utf8).write(to: file)
		let project = ProjectResourceResolver.Project(document: file, folders: [try ProjectFolder(root)], websiteRoot: nil)
		let markdown = """
		# Café

		## 日本語

		###### Navigation

		- Maps
			- Routes

		| Place | Day |
		| --- | --- |
		| Tokyo | Monday |

		[Visit](https://example.org) here.[^a]

		![City map][map]

		![](\(image.absoluteString))

		[map]: map.png

		[^a]: More information.
		"""
		var options = DocumentExporter()
		options.format = .word
		options.wordTheme = try WordExportTheme.decode(Data(#"{"version":1,"tableOfContents":{},"header":{"text":"Travel"},"footer":{"pageNumber":true}}"#.utf8))
		func prepare(_ text: String) throws -> ExportResourceWriter {
			try options.prepare(source: file, to: target, language: "fr", snapshot: Data(text.utf8), project: project)
		}
		let separated = MarkdownToWordConverter.document(from: "# Trip\n\n<!-- break -->\n\n## Route")
		guard case .paragraph(let opening) = separated.blocks.first else { throw CheckFailure() }
		try verify(opening.openingStyle == nil)
		let rich = try documentXML(prepare("**Bold** *Italic* ~~Strike~~ `Code`").data)
		for property in ["<w:b/>", "<w:i/>", "<w:strike/>", "<w:rStyle w:val=\"HTMLCode\"/>"] {
			try verify(rich.contains(property + "</w:rPr>"), property)
		}
		let plan = try prepare(markdown)
		try verify(!plan.review.required && plan.folder == nil, "\(plan.review)")
		try plan.write()
		let data = try Data(contentsOf: target)
		let parts = try WordPackage.entries(from: data, withPrefix: "")
		for (name, bytes) in parts where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
			_ = try WordXMLTreeParser.parse(bytes, partName: name)
		}
		let xml = try documentXML(data)
		for expected in ["Heading1", "Heading2", "Heading6", "Café", "日本語", "w:numPr", "w:tblHeader",
			"w:footnoteReference", "w:hyperlink", "City map", "decorative", "TOCHeading", "GWContentsBody"] {
			try verify(xml.contains(expected), expected)
		}
		try verify(xml.contains("w:ilvl w:val=\"1\""))
		try verify(parts.values.filter { $0 == png }.count == 2)
		let styles = String(decoding: parts["word/styles.xml"] ?? Data(), as: UTF8.self)
		try verify(styles.contains("w:lang w:val=\"fr\""))
		try verify(styles.contains("HTMLCode") && styles.contains("HTMLPreformatted") && !styles.contains("customStyle"))
		try verify(parts.contains { $0.key.hasPrefix("word/header") && String(decoding: $0.value, as: UTF8.self).contains("Travel") })
		try verify(parts.contains { $0.key.hasPrefix("word/footer") && String(decoding: $0.value, as: UTF8.self).contains(" PAGE ") })
		let imported = try WordDocumentImport(data: data, project: project, includeImages: true)
		try verify(imported.markdown.contains("Café") && imported.markdown.contains("City map"))
		try verify(try Data(contentsOf: file) == Data("Saved".utf8))
		let gif = Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==")!
		try gif.write(to: root.appendingPathComponent("sample.gif"))
		let animated = try prepare("![Dot](sample.gif)")
		try verify(try WordPackage.entries(from: animated.data, withPrefix: "word/media/").values.contains(gif))
		let missing = "![Plan](missing.png)"
		try verify(try prepare(missing).review.missingImages == ["missing.png"])
		let recovered = try DocumentAssets.$selected.withValue(["missing.png": .init(data: png, mediaType: "image/png", fileName: "map.png")]) {
			try prepare(missing)
		}
		let media = try WordPackage.entries(from: recovered.data, withPrefix: "word/media/")
		try verify(!recovered.review.required && media.values.contains(png))
		options.wordTheme = nil
		for separator in ThematicSeparator.allCases {
			options.separator = separator
			let body = try documentXML(prepare("Start\n\n---\n\nEnd").data)
			if let text = separator.text {
				try verify(body.contains(text) && body.contains("w:jc w:val=\"center\""))
			} else {
				try verify(!body.contains("w:jc w:val=\"center\""))
			}
		}
		options.wordTheme = try WordExportTheme.decode(Data(#"{"version":1,"thematicBreak":{"behavior":"separator","text":"Section"}}"#.utf8))
		let custom = try documentXML(prepare("Start\n\n---\n\nEnd").data)
		try verify(custom.contains("Section") && !custom.contains("• • •"))
		print("Word package, styles, navigation, lists, tables, notes, images, separators and reimport passed")
	}
}
