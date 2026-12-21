import Foundation
import ZIPFoundation

enum PowerPointImportChecks {
	private static let relPrefix = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"

	private static func relations(_ values: [(String, String, String, Bool)]) -> String {
		"<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
			+ values.map { id, type, target, external in
				"<Relationship Id=\"\(id)\" Type=\"\(relPrefix)\(type)\" Target=\"\(target)\"\(external ? " TargetMode=\"External\"" : "")/>"
			}.joined() + "</Relationships>"
	}

	private static func slide(_ shapes: String, hidden: Bool = false) -> String {
		"<p:sld xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" show=\"\(hidden ? 0 : 1)\"><p:cSld><p:spTree>\(shapes)</p:spTree></p:cSld></p:sld>"
	}

	private static func shape(_ text: String, type: String? = nil, id: Int = 2, paragraphs: String? = nil) -> String {
		let placeholder = type.map { "<p:ph type=\"\($0)\" idx=\"\(id)\"/>" } ?? ""
		return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"Shape\"/><p:cNvSpPr/><p:nvPr>\(placeholder)</p:nvPr></p:nvSpPr><p:txBody><a:bodyPr/><a:lstStyle/>\(paragraphs ?? "<a:p><a:r><a:t>\(text)</a:t></a:r></a:p>")</p:txBody></p:sp>"
	}

	private static func package(_ slides: [String], order: [Int]? = nil, extras: [String: Data] = [:]) throws -> Data {
		var entries = extras
		entries["_rels/.rels"] = Data(relations([("office", "officeDocument", "ppt/presentation.xml", false)]).utf8)
		let ids = (order ?? Array(slides.indices)).map { "<p:sldId id=\"\(256 + $0)\" r:id=\"r\($0)\"/>" }.joined()
		entries["ppt/presentation.xml"] = Data("<p:presentation xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><p:sldIdLst>\(ids)</p:sldIdLst></p:presentation>".utf8)
		entries["ppt/_rels/presentation.xml.rels"] = Data(relations(slides.indices.map { ("r\($0)", "slide", "slides/slide\($0 + 1).xml", false) }).utf8)
		for (index, xml) in slides.enumerated() { entries["ppt/slides/slide\(index + 1).xml"] = Data(xml.utf8) }
		let archive = try Archive(accessMode: .create)
		for (path, data) in entries {
			try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate) { offset, length in
				data.subdata(in: Int(offset)..<(Int(offset) + length))
			}
		}
		guard let data = archive.data else { throw CheckFailure() }
		return data
	}

	static func run(root: URL, defaults: UserDefaults) async throws {
		let files = FileManager.default
		let input = root.appendingPathComponent("Slides", isDirectory: true)
		let output = root.appendingPathComponent("Output", isDirectory: true)
		for folder in [input, output] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
		let source = input.appendingPathComponent("Lecture.PPTX")
		let image = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><circle cx="10" cy="10" r="8"/></svg>"#.utf8)
		let picture = #"<p:pic><p:nvPicPr><p:cNvPr descr="Globe"/></p:nvPicPr><p:blipFill><a:blip r:embed="globe"/></p:blipFill></p:pic>"#
		let linked = picture.replacingOccurrences(of: "embed", with: "link").replacingOccurrences(of: "globe", with: "local")
		let decorative = picture.replacingOccurrences(of: "<p:pic>", with: #"<p:pic><a:decorative val="1"/>"#)
		let chart = #"<p:graphicFrame><p:cNvPr descr="July rainfall"/></p:graphicFrame>"#
		let table = #"<p:graphicFrame><a:graphic><a:graphicData><a:tbl><a:tr><a:tc><a:txBody><a:p><a:r><a:t>Paris</a:t></a:r></a:p></a:txBody></a:tc></a:tr></a:tbl></a:graphicData></a:graphic></p:graphicFrame>"#
		let body = shape("", paragraphs: """
		<a:p><a:r><a:rPr b="1"><a:hlinkClick r:id="web"/></a:rPr><a:t>Forecast</a:t></a:r></a:p>
		<a:p><a:pPr><a:buAutoNum startAt="3"/></a:pPr><a:r><a:t>Spring</a:t></a:r></a:p>
		<a:p><a:pPr lvl="1"><a:buChar char="-"/></a:pPr><a:r><a:t>April</a:t></a:r></a:p>
		""")
		let special = shape("Footer", type: "ftr") + shape("Today", type: "dt") + shape("Page", type: "sldNum")
		let intro = shape("Weather", type: "ctrTitle") + body + table + special
		let duplicate = picture.replacingOccurrences(of: "globe", with: "copy")
		let shapes = intro + picture + duplicate + decorative + linked + chart
		let notes = slide(shape("Speaker reminder")).replacingOccurrences(of: "p:sld", with: "p:notes")
		let data = try package([slide(shape("Closing")), slide(shapes), slide(shape("Secret"), hidden: true)], order: [1, 2, 0], extras: [
			"ppt/slides/_rels/slide2.xml.rels": Data(relations([
				("web", "hyperlink", "https://example.org/", true), ("globe", "image", "../media/world.svg", false),
				("copy", "image", "../media/copy.svg", false), ("local", "image", "nearby.svg", true), ("notes", "notesSlide", "../notesSlides/notesSlide1.xml", false)
			]).utf8),
			"ppt/notesSlides/notesSlide1.xml": Data(notes.utf8),
			"ppt/media/world.svg": image, "ppt/media/copy.svg": image
		])
		try data.write(to: source)
		try image.write(to: input.appendingPathComponent("nearby.svg"))
		let settings = AppSettings(defaults: defaults)
		let originalOptions = settings.powerPointImportOptions
		defer { settings.powerPointImportOptions = originalOptions }
		try verify(originalOptions == PowerPointImportOptions())
		let store = DocumentStore(storage: DocumentStorage(root: root.appendingPathComponent("Library")), defaults: defaults)
		let bad = input.appendingPathComponent("Broken.pptx")
		let locked = input.appendingPathComponent("Locked.pptx")
		let text = input.appendingPathComponent("Plain.md")
		try Data("broken".utf8).write(to: bad)
		try Data([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]).write(to: locked)
		try Data("Plain".utf8).write(to: text)
		let noReview: DocumentImporter.Review = { _, _ in nil }
		let cancelled = await DocumentImporter.run([text, source], destination: output, settings: settings,
			includeImages: true, progress: { _, _ in }, review: noReview)
		try verify(cancelled.cancelled && cancelled.imported.count == 1 && cancelled.notices.isEmpty)
		let batch = try await store.importDocuments([bad, source, locked, text], into: store.root, settings: settings,
			includeImages: false, progress: { _, _ in }, review: { _, resources in DocumentAssets.locate(resources.missing, in: input) })
		try verify(batch.imported.map(\.lastPathComponent) == ["Lecture.md", "Plain.md"], "\(batch.failures)")
		try verify(batch.failures.count == 2 && batch.failures.last?.reason.contains("password") == true)
		try verify(batch.notices.count == 1 && batch.notices.first?.name == source.lastPathComponent)
		let url = batch.imported[0]
		let md = try String(contentsOf: url, encoding: .utf8)
		try verify(md.hasPrefix("# Weather") && md.contains("Closing\n\n[image-1]: ") && md.hasSuffix("\n"), md)
		for string in ["[**Forecast**](https://example.org/)", "3. Spring\n\t- April", "| Paris |", "July rainfall", "***\n\nSpeaker reminder"] {
			try verify(md.contains(string), md)
		}
		try verify(!md.contains("Secret") && !md.contains("Footer") && !md.contains("Today") && !md.contains("Page"))
		try verify(DocumentAssets.sources(md).count == 3 && DocumentAssets.localSources(md).count == 2)
		let project = ProjectResourceResolver.Project(document: source, folders: [])
		var options = PowerPointImportOptions()
		options.decorativeImages = true
		options.slideText = false
		let withDecorations = try PowerPointDocumentImport(source: source, project: project, options: options)
		try verify(withDecorations.markdown.contains("![][image-") && withDecorations.resources.images.count == 1)
		try verify(withDecorations.markdown.contains("Paris") && !withDecorations.markdown.contains("Forecast"))
		let interrupted = Task {
			await DocumentImporter.run([text, source], destination: output, settings: settings, includeImages: true,
				progress: { index, _ in
					if index == 1 { withUnsafeCurrentTask { $0?.cancel() } }
				}, review: noReview)
		}
		let partial = await interrupted.value
		try verify(partial.cancelled && partial.imported.count == 1 && partial.failures.isEmpty)
		settings.powerPointImportOptions = PowerPointImportOptions(slideText: true, tables: false, images: false,
			speakerNotes: false, textFormatting: false, links: false, hiddenSlides: true, decorativeImages: true,
			slideNumbers: true, dates: true, footers: true)
		let reloaded = AppSettings(defaults: defaults)
		try verify(reloaded.powerPointImportOptions == settings.powerPointImportOptions)
		let copy = await DocumentImporter.run([source], destination: output, settings: reloaded,
			includeImages: true, progress: { _, _ in }, review: noReview)
		guard let filtered = copy.imported.first else { throw CheckFailure() }
		let simple = try String(contentsOf: filtered, encoding: .utf8)
		for string in ["Secret", "Footer", "Today", "Page", "Forecast"] { try verify(simple.contains(string), simple) }
		for string in ["Speaker reminder", "Paris", "![", "**", "https"] { try verify(!simple.contains(string), simple) }
		try verify(try Data(contentsOf: source) == data)
		let large = input.appendingPathComponent("Oversize.pptx")
		try Data().write(to: large)
		let handle = try FileHandle(forWritingTo: large)
		try handle.truncate(atOffset: UInt64(PowerPointImportPackage.maximumFileSize + 1))
		try handle.close()
		let rejected = await DocumentImporter.run([large], destination: output, settings: settings,
			includeImages: true, progress: { _, _ in }, review: noReview)
		try verify(rejected.failures.first?.reason.contains("537 MB") == true)
		try files.moveItem(at: input, to: root.appendingPathComponent("Offline"))
		var exporter = DocumentExporter()
		exporter.format = .html
		let export = try exporter.prepare(source: url, to: root.appendingPathComponent("Slides.html"), language: "en")
		let html = String(decoding: export.data, as: UTF8.self)
		try verify(!export.review.required && html.components(separatedBy: image.base64EncodedString()).count == 4)
		print("PowerPoint order, formatting, options, linked and embedded images, cancellations, partial failures, size limit and offline HTML passed")
	}
}
