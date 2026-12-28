import Foundation
import UniformTypeIdentifiers

enum EBrailleWriterChecks {
	static let publication = EBrailleMetadata(creator: " A & B ", transcriber: "C <D>", copyrightYear: "2024/2/29")

	static func content(_ data: Data) throws -> String {
		try string("content.xhtml", WordPackage.entries(from: data, paths: ["content.xhtml"]))
	}

	private static func checkSettings() throws {
		let name = "eBrailleSettings-" + UUID().uuidString
		guard let defaults = UserDefaults(suiteName: name) else { throw CheckFailure() }
		defer { defaults.removePersistentDomain(forName: name) }
		let settings = AppSettings(defaults: defaults)
		let initial = EBrailleMetadata(grade: .grade2, isCompleteTranscription: true)
		try verify(settings.eBrailleMetadataDefaults == initial)

		let saved = EBrailleMetadata(creator: "Ana", transcriber: "Centro", grade: .spanishGrade1,
			copyrightYear: "2024/2/29", isCompleteTranscription: false, source: "Atlas",
			publisher: "Press", rights: "© Ana", subject: "Maps",
			descriptionText: "Northern coast\nSouthern coast", educationLevel: "College")
		settings.eBrailleCreator = saved.creator
		settings.eBrailleTranscriber = saved.transcriber
		settings.eBrailleGrade = saved.grade
		settings.eBrailleCopyrightDate = saved.copyrightYear
		settings.eBrailleIsCompleteDocument = saved.isCompleteTranscription
		settings.eBrailleSource = saved.source
		settings.eBraillePublisher = saved.publisher
		settings.eBrailleRights = saved.rights
		settings.eBrailleSubject = saved.subject
		settings.eBrailleDescription = saved.descriptionText
		settings.eBrailleEducationLevel = saved.educationLevel

		let reopened = AppSettings(defaults: defaults)
		try verify(reopened.eBrailleMetadataDefaults == saved)
		var request = DocumentExporter()
		request.format = .eBraille
		for (language, expected) in [("es", BrailleGrade.spanishGrade1), ("de-CH", .germanGrade1),
			("nl", .dutchUncontracted), ("en", .grade2)] {
			request.setEBrailleDefaults(reopened.eBrailleMetadataDefaults, language: language)
			var expectedMetadata = saved
			expectedMetadata.grade = expected
			try verify(request.eBraille == expectedMetadata)
		}
		reopened.eBrailleGrade = .usGrade1
		request.setEBrailleDefaults(reopened.eBrailleMetadataDefaults, language: "en-US")
		try verify(request.eBraille.grade == .usGrade1)
		reopened.eBrailleGrade = saved.grade
		var publication = request.eBraille
		try verify(publication.effectiveCopyrightYear == "2024-02-29")
		publication.creator = "Another author"
		publication.grade = .germanGrade2
		publication.copyrightYear = "2023-02-29"
		try verify(publication.validationMessage != nil)
		try verify(reopened.eBrailleMetadataDefaults == saved)
		try verify(AppSettings(defaults: defaults).eBrailleMetadataDefaults == saved)

		for grade in BrailleGrade.allCases {
			reopened.eBrailleGrade = grade
			try verify(AppSettings(defaults: defaults).eBrailleMetadataDefaults.grade == grade)
		}
		reopened.eBrailleIsCompleteDocument = true
		reopened.eBrailleGrade = .grade2
		for field in [\AppSettings.eBrailleCreator, \.eBrailleTranscriber, \.eBrailleCopyrightDate,
			\.eBrailleSource, \.eBraillePublisher, \.eBrailleRights, \.eBrailleSubject,
			\.eBrailleDescription, \.eBrailleEducationLevel] {
			reopened[keyPath: field] = ""
		}
		try verify(AppSettings(defaults: defaults).eBrailleMetadataDefaults == initial)
		defaults.set("unknown", forKey: "eBrailleGrade")
		try verify(AppSettings(defaults: defaults).eBrailleGrade == .grade2)
		print("eBraille defaults, persistence, publication overrides and clearing fields passed")
	}

	static func run(root: URL) async throws {
		try checkSettings()
		try await EBrailleValidationChecks.run(root: root.appendingPathComponent("validation", isDirectory: true))
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let source = root.appendingPathComponent("Book.md")
		let destination = root.appendingPathComponent("Book.ebrl")
		let sample = """
		# Book

		## Chapter

		#### Map

		A **bold** [link](https://example.org/) and a note.[^1]

		1. First
		2. Second

		| Place | Distance |
		| --- | --- |
		| Home | 12 |

		![Route](route.svg "tactile")

		[^1]: A note.
		"""
		try Data(sample.utf8).write(to: source)
		let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><circle r="5"/></svg>"#.utf8)
		try svg.write(to: root.appendingPathComponent("route.svg"))
		let project = ProjectResourceResolver.Project(document: source, folders: [try ProjectFolder(root)], websiteRoot: nil)
		let defaults = publication

		func publish(_ markdown: String, _ metadata: EBrailleMetadata, language: String = "en-US") async throws -> Data {
			var options = DocumentExporter()
			options.format = .eBraille
			options.eBraille = metadata
			return try await options.prepareExport(source: source, to: destination, language: language,
				snapshot: Data(markdown.utf8), project: project).data
		}

		for invalid in ["", "23", "2023-02-29", "2024-13", "2024--03", "2024-", "2024-12-31-01"] {
			try verify(EBrailleMetadata.normalizedCopyrightDate(invalid) == nil, invalid)
		}
		try verify(EBrailleMetadata.normalizedCopyrightDate("2026") == "2026")
		try verify(EBrailleMetadata.normalizedCopyrightDate("2026.3") == "2026-03")
		for key in [\EBrailleMetadata.creator, \.transcriber, \.copyrightYear] {
			var invalid = defaults
			invalid[keyPath: key] = " "
			do {
				_ = try await publish(sample, invalid)
				throw CheckFailure()
			} catch EBrailleExportError.invalidMetadata(let message) {
				try verify(!message.isEmpty)
			}
		}

		let unsafe = Data(#"<svg xmlns="http://www.w3.org/2000/svg"><script/></svg>"#.utf8)
		try unsafe.write(to: root.appendingPathComponent("unsafe.svg"))
		try Data([1, 2]).write(to: root.appendingPathComponent("bad.png"))
		for file in ["missing.svg", "unsafe.svg", "bad.png"] {
			do {
				_ = try await publish("![Map](\(file) \"tactile\")", defaults)
				throw CheckFailure()
			} catch EBrailleExportError.missingTactileGraphic(let name) {
				try verify(name == file)
			}
		}
		do {
			_ = try await publish("![](route.svg \"tactile\")", defaults)
			throw CheckFailure()
		} catch EBrailleExportError.tactileGraphicNeedsDescription(let name) {
			try verify(name == "route.svg")
		}
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			return try await publish(sample, defaults)
		}
		do {
			_ = try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}

		try verify(!FileManager.default.fileExists(atPath: destination.path))
		var request = DocumentExporter()
		request.format = .eBraille
		request.eBraille = defaults
		try verify(request.format.contentType.preferredFilenameExtension == "ebrl")
		let image = ExportImageResource.Resolved(data: svg, mediaType: "image/svg+xml", fileName: "route.svg")
		let recovered = try await DocumentAssets.$selected.withValue(["route.svg": image]) {
			try await request.prepareExport(source: source, to: destination, language: "en-US")
		}
		try verify(!recovered.review.required && recovered.copies.isEmpty)
		try recovered.write()
		try verify(try content(Data(contentsOf: destination)).contains("tactile-graphic"))
		let original = try Data(contentsOf: source)
		do {
			_ = try await request.prepareExport(source: source, to: source, language: "en-US")
			throw CheckFailure()
		} catch DocumentExporter.Failure.sameFile {}
		try verify(try Data(contentsOf: source) == original)

		let fallback = try await publish("![Map](missing.svg)", defaults)
		let plain = try WordPackage.entries(from: fallback, withPrefix: "")
		let body = try string("content.xhtml", plain)
		let package = try string("package.opf", plain)
		try verify(body.contains("image-description") && body.contains("<h1 ") && !body.contains("<img"))
		try verify(!package.contains("<dc:publisher>") && package.contains("a11y:tactileGraphics\">none"))
		for grade in BrailleGrade.allCases {
			var metadata = defaults
			metadata.grade = grade
			metadata.publisher = "Press"
			metadata.source = "Original"
			metadata.rights = "Rights"
			metadata.subject = "Maps"
			metadata.descriptionText = "A route"
			metadata.educationLevel = "College"
			metadata.isCompleteTranscription = false
			let language = grade.languageTag == "de" ? "de-CH" : "en-US"
			request.eBraille = metadata
			let plan = try await request.prepareExport(source: source, to: destination, language: language, project: project)
			try plan.write()
			try inspect(Data(contentsOf: destination), grade: grade, svg: svg)
		}
		print("eBraille archives, ten braille codes, metadata, tactile graphics, navigation, cancellation and recovery passed")
	}

	private static func string(_ key: String, _ parts: [String: Data]) throws -> String {
		guard let bytes = parts[key] else { throw CheckFailure() }
		return String(decoding: bytes, as: UTF8.self)
	}

	private static func inspect(_ data: Data, grade: BrailleGrade, svg: Data) throws {
		try verify(data.count >= 58 && data[8] == 0 && data[9] == 0 && data[28] == 0 && data[29] == 0)
		try verify(data[30..<58] == Data("mimetypeapplication/epub+zip".utf8))
		let parts = try WordPackage.entries(from: data, withPrefix: "")
		for key in ["META-INF/container.xml", "package.opf", "index.html", "content.xhtml"] {
			guard let bytes = parts[key] else { throw CheckFailure() }
			let parser = XMLParser(data: bytes)
			parser.shouldProcessNamespaces = true
			parser.shouldResolveExternalEntities = false
			try verify(parser.parse() && parser.parserError == nil, key)
		}
		try verify(try string("META-INF/container.xml", parts).contains("full-path=\"package.opf\""))
		let opf = try string("package.opf", parts)
		let nav = try string("index.html", parts)
		let body = try string("content.xhtml", parts)
		let tag = ["de": "de-Brai-CH", "en": "en-Brai-US"][grade.languageTag] ?? grade.languageTag + "-Brai"
		for value in ["<dc:format>eBraille 1.0", "<dc:language>\(tag)", "A &amp; B", "C &lt;D&gt;", "2024-02-29",
			"brailleCellType\">6", "brailleSystem\">\(grade.systemName)", "completeTranscription\">false",
			"tactileGraphics\">SVG", "Press", "Original", "Rights", "Maps", "A route", "College"] {
			try verify(opf.components(separatedBy: value).count == 2, value)
		}
		try verify(nav.contains(#"<nav epub:type="toc" id="toc" role="doc-toc">"#))
		try verify(opf.contains(#"href="content.xhtml" media-type="application/xhtml+xml" properties="svg""#))
		try verify(nav.contains("rel=\"publication\" href=\"package.opf\""))
		try verify(parts["style.css"] != nil && parts.values.contains(svg))
		// The parser adds a fourth heading for Footnotes.
		for index in 1...4 {
			try verify(nav.contains("content.xhtml#heading-\(index)\""))
			try verify(body.components(separatedBy: "id=\"heading-\(index)\"").count == 2)
		}
		try verify(!body.contains("heading-5") && !opf.contains("www.idpf.org/epub/vocab/package/a11y"))
		for value in ["<ol", "<table>", "<th scope=\"col\">", "https://example.org/", "tactile-graphic", "lang=\"\(tag)\""] {
			try verify(body.contains(value), value)
		}
		let links = body.matches(of: /href="#([^"]+)"/)
		try verify(links.count >= 2, "Footnote reference and return")
		for link in links { try verify(body.contains("id=\"\(link.1)\"")) }
		for markup in [body, nav] {
			let document = try XMLDocument(xmlString: markup, options: [.nodeLoadExternalEntitiesNever])
			let text = document.rootElement()?.stringValue ?? ""
			try verify(text.unicodeScalars.contains { (0x2801...0x283f).contains($0.value) })
			try verify(text.unicodeScalars.allSatisfy { $0.properties.isWhitespace || (0x2800...0x283f).contains($0.value) }, grade.rawValue)
		}
	}
}
