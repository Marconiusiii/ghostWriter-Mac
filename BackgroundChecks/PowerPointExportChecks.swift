import Foundation

enum PowerPointExportChecks {
	static func content(_ data: Data) throws -> String {
		let parts = try WordPackage.entries(from: data, withPrefix: "ppt/slides/slide")
		return parts.values.map { String(decoding: $0, as: UTF8.self) }.joined()
	}

	static func checkNotesMaster(_ parts: [String: Data], expected: Bool) throws {
		let xml = String(decoding: parts["ppt/presentation.xml"] ?? Data(), as: UTF8.self)
		guard let master = xml.range(of: "<p:sldMasterIdLst>"),
			let slides = xml.range(of: "<p:sldIdLst>") else { throw CheckFailure() }
		try verify((parts["ppt/notesMasters/notesMaster1.xml"] != nil) == expected)
		if let notes = xml.range(of: "<p:notesMasterIdLst>") {
			try verify(expected && master.lowerBound < notes.lowerBound && notes.lowerBound < slides.lowerBound,
				"The notes master list must follow the slide master list and precede the slide list.")
		} else {
			try verify(!expected, "Missing notes master list")
		}
	}

	static func run(root: URL) async throws {
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let source = root.appendingPathComponent("Presentation.md")
		let image = root.appendingPathComponent("map.png")
		let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
		try png.write(to: image)
		try Data("Original".utf8).write(to: source)
		let target = root.appendingPathComponent("Slides.pptx")
		let project = ProjectResourceResolver.Project(document: source, folders: [try ProjectFolder(root)], websiteRoot: nil)
		var request = DocumentExporter()
		request.format = .powerPoint
		let text = """
		# Travel & Maps

		Welcome

		## First stop

		- **Visit** [Paris](https://example.org)
		- London

		---

		Private speaker notes

		## Schedule

		| City | Days |
		| --- | --- |
		| Paris | 3 |

		## Route

		![City map](map.png)
		"""
		for theme in PowerPointTheme.allCases {
			request.presentationStyle.theme = theme
			for pair in theme.palette.testedTextPairs {
				try verify(PowerPointTheme.contrastRatio(foreground: pair.foreground, background: pair.background) >= 4.5)
			}
			let plan = try await request.preparePresentation(source: source, to: target, language: "fr_CA",
				snapshot: Data(text.utf8), title: "Travel", project: project)
			try verify(!plan.review.required && plan.folder == nil)
			let parts = try WordPackage.entries(from: plan.data, withPrefix: "")
			try checkNotesMaster(parts, expected: true)
			for (path, bytes) in parts where path.hasSuffix(".xml") || path.hasSuffix(".rels") {
				let parser = XMLParser(data: bytes)
				parser.shouldProcessNamespaces = true
				parser.shouldResolveExternalEntities = false
				try verify(parser.parse() && parser.parserError == nil, path)
			}
			func xml(_ path: String) -> String { String(decoding: parts["ppt/" + path] ?? Data(), as: UTF8.self) }
			try verify(xml("slides/slide1.xml").contains("Travel &amp; Maps"))
			let first = xml("slides/slide2.xml")
			try verify(first.contains("fr-CA") && first.contains("a:buChar") && !first.contains("Private speaker notes"))
			try verify(xml("slides/_rels/slide2.xml.rels").contains("https://example.org"))
			try verify(xml("notesSlides/notesSlide2.xml").contains("Private speaker notes"))
			try verify(xml("slides/slide3.xml").contains("<a:tbl>"))
			try verify(xml("slides/slide4.xml").contains("descr=\"City map\"") && parts.values.contains(png))
			try verify(xml("slides/slide5.xml").isEmpty)
			try verify(xml("theme/theme1.xml").contains(theme.palette.background))
		}
		let withoutNotes = try await request.preparePresentation(source: source, to: target, language: "en",
			snapshot: Data("# Title\n\n## Slide\n\nBody".utf8), title: "Title", project: project)
		try checkNotesMaster(WordPackage.entries(from: withoutNotes.data, withPrefix: "ppt/"), expected: false)
		let heading = "An introduction to the history of accessible publishing"
		let sourceText = "# \(heading)\n\nBy Alex\n\n## \(heading)\n\nBody\n\n## Next\n\nLast"
		let wrapped = try request.prepare(source: source, to: target, language: "en", snapshot: Data(sourceText.utf8))
		let wrappedParts = try WordPackage.entries(from: wrapped.data, withPrefix: "ppt/slides/")
		for index in 1...2 {
			let xml = String(decoding: wrappedParts["ppt/slides/slide\(index).xml"] ?? Data(), as: UTF8.self)
			let shapes = xml.components(separatedBy: "<p:sp>")
			guard shapes.count == 3,
				let titleY = shapes[1].firstMatch(of: #/<a:off x="\d+" y="(\d+)"/#).flatMap({ Int($0.1) }),
				let titleHeight = shapes[1].firstMatch(of: #/<a:ext cx="\d+" cy="(\d+)"/#).flatMap({ Int($0.1) }),
				let bodyY = shapes[2].firstMatch(of: #/<a:off x="\d+" y="(\d+)"/#).flatMap({ Int($0.1) }) else {
				throw CocoaError(.fileReadCorruptFile)
			}
			try verify(titleHeight > (index == 1 ? 1_400_000 : 822_960))
			try verify(titleY + titleHeight < bodyY)
			try verify(shapes[1].contains(heading) && shapes[2].contains(index == 1 ? "By Alex" : "Body"))
		}
		try verify(wrappedParts["ppt/slides/slide3.xml"] != nil && wrappedParts["ppt/slides/slide4.xml"] == nil)
		let tooLong = String(repeating: "Wide title ", count: 80).trimmingCharacters(in: .whitespaces)
		do {
			_ = try request.prepare(source: source, to: target, language: "en", snapshot: Data("# \(tooLong)".utf8))
			throw CheckFailure()
		} catch PowerPointExportError.titleTooLong(let title) {
			try verify(title == tooLong)
		}
		var custom = PresentationStyle()
		custom.layout.size = .standard
		custom[.heading].family = "GhostWriter Missing Heading Font"
		custom[.heading].fallback = .georgia
		custom[.body].family = "Verdana"
		custom[.body].size = 20
		custom[.body].linePercent = 125
		custom[.body].alignment = .right
		custom[.table].size = 16
		custom[.notes].size = 15
		custom[color: .header] = "232456"
		custom[color: .codeBackground] = "FFEEAA"
		request.presentationStyle = custom
		let extended = text + "\n\n## Example\n\n~~~\nlet x = 1\n~~~"
		let customPlan = try await request.preparePresentation(source: source, to: target, language: "en",
			snapshot: Data(extended.utf8), title: "Travel", project: project)
		let customParts = try WordPackage.entries(from: customPlan.data, withPrefix: "ppt/")
		func part(_ name: String) -> String { String(decoding: customParts["ppt/" + name] ?? Data(), as: UTF8.self) }
		try verify(part("presentation.xml").contains("cx=\"9144000\""))
		let theme = part("theme/theme1.xml")
		try verify(!theme.contains("GhostWriter Missing Heading Font"))
		try verify(custom[.heading].family == "GhostWriter Missing Heading Font")
		try verify(theme.contains("Georgia") && theme.contains("Verdana") && theme.contains("232456"))
		let slide = part("slides/slide2.xml")
		try verify(slide.contains("125000") && slide.contains("algn=\"r\"") && slide.contains("sz=\"2000\""))
		try verify(part("slides/slide3.xml").contains("sz=\"1600\""))
		try verify(part("notesSlides/notesSlide2.xml").contains("sz=\"1500\""))
		try verify(part("slides/slide5.xml").contains("FFEEAA"))
		request.presentationStyle = PresentationStyle()
		let remote = "https://example.org/map.png"
		let mock = try await PowerPointImageLoader.load(sources: [remote, "diagram.svg"], localImages: [
			"diagram.svg": .init(data: Data("<svg/>".utf8), mediaType: "image/svg+xml")
		], fetch: { url in
			guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
				headerFields: ["Content-Type": "image/png"]) else { throw CheckFailure() }
			return (png, response)
		}, rasterizeSVG: { _ in png })
		try verify(mock[remote]?.data == png && mock["diagram.svg"]?.mediaType == "image/png")
		let full = "## Full slide\n\n" + String(repeating: "Long paragraph. ", count: 300)
		do {
			_ = try request.prepare(source: source, to: target, language: "en", snapshot: Data(full.utf8))
			throw CheckFailure()
		} catch PowerPointExportError.slideTooFull("Full slide") {}
		let missing = Data("## Map\n\n![Map](missing.png)".utf8)
		let denied = try await request.preparePresentation(source: source, to: target, language: "en",
			snapshot: missing, title: "Map", project: project)
		try verify(denied.review.missingImages == ["missing.png"])
		let repaired = try await DocumentAssets.$selected.withValue(["missing.png": .init(data: png, mediaType: "image/png", fileName: "map.png")]) {
			try await request.preparePresentation(source: source, to: target, language: "en",
				snapshot: missing, title: "Map", project: project)
		}
		try verify(!repaired.review.required && (try WordPackage.entries(from: repaired.data, withPrefix: "ppt/media/")).values.contains(png))
		try verify(try Data(contentsOf: source) == Data("Original".utf8))
		print("PowerPoint themes, slides, tables, speaker notes, links and image recovery passed")
	}
}
