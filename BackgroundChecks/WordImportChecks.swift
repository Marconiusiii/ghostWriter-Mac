import Foundation
import ZIPFoundation

enum WordImportChecks {
	static func run(root: URL, defaults: UserDefaults) async throws {
		let fm = FileManager.default
		let output = root.appendingPathComponent("Output", isDirectory: true)
		let input = root.appendingPathComponent("Input", isDirectory: true)
		for folder in [input, output] {
			try fm.createDirectory(at: folder, withIntermediateDirectories: true)
		}
		let settings = AppSettings(defaults: defaults)
		let store = DocumentStore(storage: DocumentStorage(root: root.appendingPathComponent("Library")), defaults: defaults)
		let file = input.appendingPathComponent("Draft.DOCX")
		let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><circle cx="5" cy="5" r="4"/></svg>"#.utf8)
		let xml = """
		<w:document xmlns:w="urn:word" xmlns:r="urn:rels" xmlns:a="urn:drawing"><w:body>
		<w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>Trip</w:t></w:r></w:p>
		<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Bold</w:t></w:r>
		<w:r><w:drawing><a:docPr name="Picture 1" descr="Map"/><a:cNvPr name="Trip map.png"/><a:blip r:embed="map"/></w:drawing></w:r></w:p>
		<w:p><w:r><w:drawing><a:docPr descr="Linked"/><a:blip r:link="linked"/></w:drawing></w:r></w:p>
		<w:p><w:r><w:drawing><a:docPr descr="Remote"/><a:blip r:link="remote"/></w:drawing></w:r></w:p>
		<w:p><w:r><w:rPr><w:i/></w:rPr><w:t>Italic</w:t></w:r></w:p>
		<w:p><w:r><w:rPr><w:u w:val="single"/></w:rPr><w:t>Under</w:t></w:r></w:p>
		<w:p><w:r><w:rPr><w:strike/></w:rPr><w:t>Old</w:t></w:r></w:p>
		<w:p><w:r><w:rPr><w:rStyle w:val="HTMLCode"/></w:rPr><w:t>inline</w:t></w:r></w:p>
		<w:p><w:hyperlink r:id="web"><w:r><w:t>Site</w:t></w:r></w:hyperlink></w:p>
		<w:p><w:pPr><w:pStyle w:val="Quote"/></w:pPr><w:r><w:t>Quote</w:t></w:r></w:p>
		<w:p><w:pPr><w:pStyle w:val="HTMLPreformatted"/></w:pPr><w:r><w:t>sample</w:t></w:r></w:p>
		<w:p><w:pPr><w:numPr><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>First</w:t></w:r></w:p>
		<w:p><w:pPr><w:numPr><w:ilvl w:val="1"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Sub</w:t></w:r></w:p>
		<w:tbl><w:tr><w:tc><w:p><w:r><w:t>Cell</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
		<w:p><w:r><w:footnoteReference w:id="1"/></w:r><w:r><w:endnoteReference w:id="2"/></w:r></w:p>
		</w:body></w:document>
		"""
		let relationships = """
		<Relationships>
		<Relationship Id="map" Type="urn:rels/image" Target="media/map.svg"/>
		<Relationship Id="linked" Type="urn:rels/image" Target="local.svg" TargetMode="External"/>
		<Relationship Id="remote" Type="urn:rels/image" Target="https://example.org/map.jpg" TargetMode="External"/>
		<Relationship Id="web" Type="urn:rels/hyperlink" Target="https://example.org/" TargetMode="External"/>
		</Relationships>
		"""
		let archive = try Archive(accessMode: .create)
		func add(_ path: String, _ data: Data) throws {
			try archive.addEntry(with: "word/" + path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate) { pos, length in
				data.subdata(in: Int(pos)..<(Int(pos) + length))
			}
		}
		try add("document.xml", Data(xml.utf8))
		try add("_rels/document.xml.rels", Data(relationships.utf8))
		try add("media/map.svg", svg)
		try add("numbering.xml", Data(#"<numbering><abstractNum abstractNumId="0"><lvl ilvl="0"><numFmt val="decimal"/></lvl><lvl ilvl="1"><numFmt val="bullet"/></lvl></abstractNum><num numId="1"><abstractNumId val="0"/></num></numbering>"#.utf8))
		try add("footnotes.xml", Data(#"<footnotes><footnote id="1"><p><r><t>Note</t></r></p></footnote></footnotes>"#.utf8))
		try add("endnotes.xml", Data(#"<endnotes><endnote id="2"><p><r><t>End</t></r></p></endnote></endnotes>"#.utf8))
		guard let data = archive.data else { throw CheckFailure() }
		try data.write(to: file)
		try svg.write(to: input.appendingPathComponent("local.svg"))
		let bad = input.appendingPathComponent("Damaged.docx")
		let locked = input.appendingPathComponent("Locked.docx")
		let text = input.appendingPathComponent("Text.txt")
		try Data("Bad".utf8).write(to: bad)
		try (Data([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]) + Data("EncryptedPackage".utf16.flatMap { [UInt8($0), 0] })).write(to: locked)
		try Data("Plain".utf8).write(to: text)
		let review: DocumentImporter.Review = { _, resources in
			DocumentAssets.locate(resources.missing, in: input)
		}
		let batch = try await store.importDocuments([bad, file, locked, text], into: store.root, settings: settings,
			includeImages: true, progress: { _, _ in }, review: review)
		try verify(batch.failures.count == 2 && batch.failures.last?.reason.contains("password") == true, "\(batch.failures)")
		try verify(batch.imported.map(\.lastPathComponent) == ["Draft.md", "Text.md"])
		let copy = try String(contentsOf: batch.imported[0], encoding: .utf8)
		for expected in [
			"*Italic*", "<u>Under</u>", "~~Old~~", "`inline`",
			"## Trip", "**Bold**![Map][image-1]", "![Linked][image-2]", "![Remote][image-3]",
			"[image-1]: Draft-images/Trip-map.svg", "[image-3]: https://example.org/map.jpg",
			"[Site](https://example.org/)", "> Quote", "```\nsample", "1. First", "\t- Sub",
			"| Cell |", "[^1]: Note", "[^endnote-2]: End"
		] {
			try verify(copy.contains(expected), "Missing \(expected) in \(copy)")
		}
		let without = await DocumentImporter.run([file], destination: output, settings: settings,
			includeImages: false, progress: { _, _ in }, review: { _, _ in nil })
		guard let first = without.imported.first else { throw CheckFailure() }
		let plain = try String(contentsOf: first, encoding: .utf8)
		try verify(!plain.contains(DocumentAssets.prefix) && plain.contains("Map") && plain.contains("local.svg"))
		let cancelled = await DocumentImporter.run([file], destination: output, settings: settings,
			includeImages: true, progress: { _, _ in }, review: { _, _ in nil })
		try verify(cancelled.cancelled && cancelled.imported.isEmpty)
		let grant = try await settings.projectFolders.add(input)
		let external = await DocumentImporter.run([file], destination: output, settings: settings,
			includeImages: true, progress: { _, _ in }, review: { _, _ in nil })
		settings.projectFolders.remove(grant)
		guard let second = external.imported.first else { throw CheckFailure() }
		try verify(second.lastPathComponent == "Draft 2.md")
		try verify(try Data(contentsOf: file) == data)
		try fm.moveItem(at: input, to: root.appendingPathComponent("Offline"))
		var exporter = DocumentExporter()
		exporter.format = .html
		for url in [batch.imported[0], second] {
			let export = try exporter.prepare(source: url, to: root.appendingPathComponent("Word.html"), language: "en")
			let html = String(decoding: export.data, as: UTF8.self)
			try verify(!export.review.required && html.components(separatedBy: svg.base64EncodedString()).count == 3)
		}
		print("Word structure, mixed batches, damaged and protected files, image recovery, cancellation and offline HTML passed")
	}
}
