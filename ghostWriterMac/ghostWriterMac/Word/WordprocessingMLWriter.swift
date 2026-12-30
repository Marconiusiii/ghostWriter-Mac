import Foundation
import ImageIO

nonisolated enum WordprocessingMLWriter {
	private struct NumberingKey: Hashable {
		var identifier: String
		var isBullet: Bool
		var start: Int
	}

	private struct HyperlinkRelationship {
		var id: String
		var target: String
	}

	private struct ImagePart {
		var id: String
		var fileName: String
		var data: Data
		var contentType: String
	}

	private struct WritingContext {
		var resources: ProjectExportResources?
		var documentLanguage: String
		var language: String?
		var theme: WordExportTheme?
		var openingRunStyle: WordThemeStyle?
		var inTable = false
		var followingParagraphIndent: Double?
		var bookmarksHeadings = false
		var headingNumber = 0
		var chapterNumber = 0
		var noteNumbers: [String: Int] = [:]
		var noteOrder: [String] = []
		var noteTotals: [String: Int] = [:]
		var noteReferences: [String: [String]] = [:]
		var nextNoteBookmark = 1000000000

		mutating func bookmarked(_ xml: String, name: String) -> String {
			nextNoteBookmark += 1
			return "<w:bookmarkStart w:id=\"\(nextNoteBookmark)\" w:name=\"\(name)\"/>" + xml
				+ "<w:bookmarkEnd w:id=\"\(nextNoteBookmark)\"/>"
		}

		var hyperlinks: [HyperlinkRelationship] = []
		var images: [ImagePart] = []
		let imageBudget = ExportImageResource.Budget()

		mutating func hyperlinkID(for target: String) -> String {
			let id = "rIdHyperlink\(hyperlinks.count + 1)"
			hyperlinks.append(HyperlinkRelationship(id: id, target: target))
			return id
		}

		mutating func noteLink(anchor: String, name: String, runs: String) -> String {
			let id = hyperlinkID(for: "#" + anchor)
			return "<w:hyperlink r:id=\"\(id)\" w:tooltip=\"\(WordprocessingMLWriter.xmlAttribute(name))\">\(runs)</w:hyperlink>"
		}

		mutating func addImage(_ image: WordImage) -> ImagePart? {
			let target = image.externalTarget ?? image.fileName
			let resolved = image.data == nil ? resources?.embeddedImage(target, budget: imageBudget) : nil
			let ext = URL(fileURLWithPath: resolved?.fileName ?? image.fileName).pathExtension.lowercased()
			guard let data = image.data ?? resolved?.data,
				image.data == nil || imageBudget.include(data),
				ext != "svg", ExportImageResource.isValidDocumentImage(data, extension: ext) else {
				resources?.unavailableImage(target)
				return nil
			}
			let fileName = "image\(images.count + 1).\(ext)"
			let part = ImagePart(
				id: "rIdImage\(images.count + 1)",
				fileName: fileName,
				data: data,
				contentType: imageContentType(for: ext)
			)
			images.append(part)
			return part
		}
	}

	static func write(
		title: String,
		document: WordDocumentModel,
		resources: ProjectExportResources? = nil,
		documentLanguage: String = DocumentLanguage.resolvedTag(""),
		theme: WordExportTheme? = nil,
		exportDate: Date = Date()
	) throws -> Data {
		let numberingKeys = try collectNumberingKeys(document.blocks + document.footnotes.keys.sorted().flatMap { document.footnotes[$0] ?? [] })
		let numberingIDs = Dictionary(
			uniqueKeysWithValues: numberingKeys.enumerated().map { ($0.element, $0.offset + 1) }
		)
		var context = WritingContext(resources: resources, documentLanguage: documentLanguage, theme: theme)
		func countReferences(_ blocks: [WordBlock]) {
			for block in blocks {
				switch block {
				case .paragraph(let paragraph):
					for run in paragraph.runs {
						if let label = run.footnoteLabel { context.noteTotals[label, default: 0] += 1 }
					}
				case .table(let table):
					for row in table.rows { for cell in row.cells { countReferences(cell) } }
				}
			}
		}
		countReferences(document.blocks)
		let contents = theme?.tableOfContents.map { WordContents(document: document, options: $0, recognizesSubtitle: theme?.title != nil && theme?.subtitle != nil) }
		let hasContents = contents?.entries.isEmpty == false
		context.bookmarksHeadings = hasContents || document.blocks.contains {
			if case .paragraph(let p) = $0 { return p.startsSourceDocument }
			return false
		}
		var precedingHeading: Int?
		var body = try document.blocks.enumerated().map { index, block in
			context.followingParagraphIndent = nil
			switch block {
			case .table: precedingHeading = nil
			case .paragraph(let paragraph):
				if paragraph.startsSourceDocument { precedingHeading = nil }
				if let level = paragraph.headingLevel {
					precedingHeading = level
				} else if paragraph.list != nil || paragraph.isBlockQuote || paragraph.isCodeBlock || paragraph.isThematicSeparator || paragraph.runs.contains(where: { $0.image != nil }) {
					precedingHeading = nil
				} else if paragraph.runs.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
					if let level = precedingHeading, let rule = theme?.paragraphAfterHeading, rule.headingLevels.contains(level) {
						context.followingParagraphIndent = rule.firstLineIndent
					}
					precedingHeading = nil
				}
			}
			let prefix = hasContents && index == contents?.insertionIndex
				? contents!.xml + "<w:bookmarkStart w:id=\"0\" w:name=\"GWContentsBody\"/>" : ""
			return prefix + (try blockXML(block, numberingIDs: numberingIDs, context: &context))
		}.joined()
		if hasContents { body += "<w:bookmarkEnd w:id=\"0\"/>" }

		var notesXML = ""
		let noteOrder = context.noteOrder
		for label in noteOrder {
			guard let number = context.noteNumbers[label], let note = document.footnotes[label] else { continue }
			var paragraphs = try note.map { try blockXML($0, numberingIDs: numberingIDs, context: &context) }.joined()
			let nativeMarker = "<w:r><w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr><w:footnoteRef/></w:r><w:r><w:t xml:space=\"preserve\"> </w:t></w:r>"
			let marker = context.bookmarked(nativeMarker, name: "GWNoteBody\(number)")
			if paragraphs.hasPrefix("<w:p>") {
				let tag = paragraphs.hasPrefix("<w:p><w:pPr>") ? "</w:pPr>" : "<w:p>"
				if let end = paragraphs.range(of: tag)?.upperBound { paragraphs.insert(contentsOf: marker, at: end) }
			} else { paragraphs = "<w:p>" + marker + "</w:p>" + paragraphs }
			let returnPrefix = DocumentLanguage.baseLanguage(of: documentLanguage) == "nl"
				? "Terug naar " : "Return to "
			let returns = (context.noteReferences[label] ?? []).enumerated().map { index, name in
				let run = "<w:r><w:rPr><w:u w:val=\"single\"/></w:rPr><w:t xml:space=\"preserve\"> ↩\(name)</w:t></w:r>"
				return context.noteLink(anchor: "GWNoteRef\(number)_\(index + 1)", name: returnPrefix + name, runs: run)
			}.joined()
			if paragraphs.hasSuffix("</w:p>") {
				paragraphs.insert(contentsOf: returns, at: paragraphs.index(paragraphs.endIndex, offsetBy: -6))
			} else {
				paragraphs += "<w:p>" + returns + "</w:p>"
			}
			notesXML += "<w:footnote w:id=\"\(number)\">\(paragraphs)</w:footnote>"
		}
		// Retain definitions still awaiting a reference in a draft.
		for label in document.footnotes.keys.sorted() where context.noteNumbers[label] == nil {
			body += "<w:p><w:r><w:t>[^\(xmlText(label))]:</w:t></w:r></w:p>"
			body += try document.footnotes[label]!.map { try blockXML($0, numberingIDs: numberingIDs, context: &context) }.joined()
		}
		let hyperlinkXML = context.hyperlinks.map { relationship in
			"<Relationship Id=\"\(relationship.id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink\" Target=\"\(xmlAttribute(relationship.target))\" TargetMode=\"External\"/>"
		}.joined()
		let imageXML = context.images.map { image in
			"<Relationship Id=\"\(image.id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/\(xmlAttribute(image.fileName))\"/>"
		}.joined()

		let pageParts = try pageContentParts(theme, title: title, document: document, date: exportDate)
		let pageRelationships = pageParts.map { part in
			"<Relationship Id=\"rId\(part.name)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\(part.kind)\" Target=\"\(part.name).xml\"/>"
		}.joined()
		let pageOverrides = pageParts.map { part in
			"<Override PartName=\"/word/\(part.name).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.\(part.kind)+xml\"/>"
		}.joined()
		let namespaces = #"xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" xmlns:adec="http://schemas.microsoft.com/office/drawing/2017/decorative""#
		let documentXML = xmlHeader + """
		<w:document \(namespaces)><w:body>\(body)\(pageXML(theme?.page, parts: pageParts, differentFirstPage: theme?.differentFirstPage == true))</w:body></w:document>
		"""
		var documentRelationships = xmlHeader + """
		<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="rIdNumbering" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/>\(hyperlinkXML)\(imageXML)\(pageRelationships)</Relationships>
		"""

		if hasContents {
			documentRelationships = documentRelationships.replacingOccurrences(of: "</Relationships>", with: "<Relationship Id=\"rIdSettings\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings\" Target=\"settings.xml\"/></Relationships>")
		}
		var entries: [String: Data] = [
			"[Content_Types].xml": data(contentTypesXML(images: context.images).replacingOccurrences(of: "</Types>", with: pageOverrides + "</Types>")),
			"_rels/.rels": data(packageRelationshipsXML),
			"docProps/core.xml": data(corePropertiesXML(title: theme?.metadata?.title ?? title, language: documentLanguage, author: theme?.metadata?.author)),
			"docProps/app.xml": data(appPropertiesXML),
			"word/document.xml": data(documentXML),
			"word/_rels/document.xml.rels": data(documentRelationships),
			"word/styles.xml": data(stylesXML(language: documentLanguage, theme: theme)),
			"word/numbering.xml": data(try numberingXML(keys: numberingKeys))
		]
		if hasContents {
			entries["word/settings.xml"] = data(xmlHeader + "<w:settings xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:updateFields w:val=\"true\"/></w:settings>")
			let types = String(decoding: entries["[Content_Types].xml"]!, as: UTF8.self)
			entries["[Content_Types].xml"] = data(types.replacingOccurrences(of: "</Types>", with: "<Override PartName=\"/word/settings.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml\"/></Types>"))
		}
		if !notesXML.isEmpty {
			let rel = "<Relationship Id=\"rIdFootnotes\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footnotes\" Target=\"footnotes.xml\"/>"
			entries["word/_rels/document.xml.rels"] = data(documentRelationships.replacingOccurrences(of: "</Relationships>", with: rel + "</Relationships>"))
			let type = "<Override PartName=\"/word/footnotes.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml\"/>"
			let types = String(decoding: entries["[Content_Types].xml"]!, as: UTF8.self)
			entries["[Content_Types].xml"] = data(types.replacingOccurrences(of: "</Types>", with: type + "</Types>"))
			entries["word/footnotes.xml"] = data(xmlHeader + "<w:footnotes " + namespaces + "><w:footnote w:type=\"separator\" w:id=\"-1\"><w:p><w:r><w:separator/></w:r></w:p></w:footnote><w:footnote w:type=\"continuationSeparator\" w:id=\"0\"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>" + notesXML + "</w:footnotes>")
			if !hyperlinkXML.isEmpty || !imageXML.isEmpty {
				entries["word/_rels/footnotes.xml.rels"] = data(xmlHeader + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" + hyperlinkXML + imageXML + "</Relationships>")
			}
		}
		for image in context.images {
			entries["word/media/\(image.fileName)"] = image.data
		}
		for part in pageParts { entries["word/\(part.name).xml"] = data(part.xml) }
		return try WordPackage.create(entries: entries)
	}

	private static func blockXML(
		_ block: WordBlock,
		numberingIDs: [NumberingKey: Int],
		context: inout WritingContext
	) throws -> String {
		try Task.checkCancellation()
		switch block {
		case .paragraph(let paragraph):
			return try paragraphXML(
				paragraph,
				numberingIDs: numberingIDs,
				context: &context
			)
		case .table(let table):
			return try tableXML(
				table,
				numberingIDs: numberingIDs,
				context: &context
			)
		}
	}

	private static func paragraphXML(
		_ paragraph: WordParagraph,
		numberingIDs: [NumberingKey: Int],
		context: inout WritingContext
	) throws -> String {
		if paragraph.isThematicSeparator && paragraph.runs.isEmpty && !paragraph.pageBreakBefore { return "" }
		let previousOpeningStyle = context.openingRunStyle
		let openingStyle: WordThemeStyle?
		if context.theme?.title != nil, context.theme?.subtitle != nil {
			openingStyle = paragraph.openingStyle == "title" ? context.theme?.title
				: paragraph.openingStyle == "subtitle" ? context.theme?.subtitle : nil
		} else { openingStyle = nil }
		context.openingRunStyle = openingStyle
		let baseStyle: WordThemeStyle? = paragraph.headingLevel.flatMap { context.theme?.headings?[String($0)] }
			?? (paragraph.isCodeBlock ? context.theme?.code : paragraph.isBlockQuote ? context.theme?.quote : paragraph.list != nil ? context.theme?.list : nil)
		let pageBreakAfter = !context.inTable && (openingStyle?.pageBreakAfter ?? baseStyle?.pageBreakAfter ?? context.theme?.body?.pageBreakAfter ?? false)
		let previousLanguage = context.language
		context.language = paragraph.language
		defer {
			context.openingRunStyle = previousOpeningStyle
			context.language = previousLanguage
		}
		var properties = ""
		if let level = paragraph.headingLevel {
			properties += "<w:pStyle w:val=\"Heading\(max(1, min(6, level)))\"/>"
		} else if paragraph.isBlockQuote {
			properties += "<w:pStyle w:val=\"Quote\"/>"
		} else if paragraph.isCodeBlock {
			properties += "<w:pStyle w:val=\"HTMLPreformatted\"/>"
		}
		if paragraph.list != nil && context.theme?.list != nil {
			properties += "<w:pStyle w:val=\"ListParagraph\"/>"
		}
		var directStyle = openingStyle
		if !context.inTable, let indent = context.followingParagraphIndent {
			if directStyle == nil { directStyle = WordThemeStyle() }
			directStyle?.firstLineIndent = indent
		}
		if paragraph.pageBreakBefore {
			if directStyle == nil { directStyle = WordThemeStyle() }
			directStyle?.pageBreakBefore = true
		}
		properties += styleParagraphProperties(directStyle)
		if let list = paragraph.list {
			let key: NumberingKey
			switch list.kind {
			case .bullet:
				key = NumberingKey(identifier: list.identifier, isBullet: true, start: 1)
			case .numbered(let start):
				key = NumberingKey(identifier: list.identifier, isBullet: false, start: start)
			}
			if let numberID = numberingIDs[key] {
				properties += "<w:numPr><w:ilvl w:val=\"\(max(0, min(8, list.level)))\"/><w:numId w:val=\"\(numberID)\"/></w:numPr>"
			}
		}
		if paragraph.isThematicSeparator { properties += "<w:jc w:val=\"center\"/>" }
		let pPr = properties.isEmpty ? "" : "<w:pPr>\(properties)</w:pPr>"
		var runs = try paragraph.runs.map {
			try Task.checkCancellation()
			return runXML($0, context: &context)
		}.joined()
		if paragraph.startsSourceDocument {
			context.chapterNumber += 1
			runs = context.bookmarked(runs, name: "GWDocument\(context.chapterNumber)")
		}
		var start = ""
		var end = ""
		if context.bookmarksHeadings, paragraph.headingLevel != nil {
			context.headingNumber += 1
			start = "<w:bookmarkStart w:id=\"\(context.headingNumber)\" w:name=\"GWHeading\(context.headingNumber)\"/>"
			end = "<w:bookmarkEnd w:id=\"\(context.headingNumber)\"/>"
		}
		return "<w:p>\(pPr)\(start)\(runs)\(end)\(pageBreakAfter ? "<w:r><w:br w:type=\"page\"/></w:r>" : "")</w:p>"
	}

	private static func runXML(
		_ run: WordRun,
		context: inout WritingContext
	) -> String {
		if let label = run.footnoteLabel {
			let style = "<w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr>"
			let number = context.noteNumbers[label] ?? (context.noteOrder.count + 1)
			let first = context.noteNumbers[label] == nil
			if first {
				context.noteNumbers[label] = number
				context.noteOrder.append(label)
			}
			let index = (context.noteReferences[label]?.count ?? 0) + 1
			let mark = FootnoteMark(kind: .reference, label: label, number: number, occurrence: index,
									totalReferences: context.noteTotals[label, default: 1])
			let name = mark.referenceName
			context.noteReferences[label, default: []].append(name)
			let suffix = first ? String(name.dropFirst(String(number).count)) : name
			let reference = first ? "<w:r>\(style)<w:footnoteReference w:id=\"\(number)\"/></w:r>" : ""
			let text = suffix.isEmpty ? "" : "<w:r>\(style)<w:t>\(suffix)</w:t></w:r>"
			let prefix = DocumentLanguage.baseLanguage(of: context.language ?? context.documentLanguage) == "nl"
				? "Voetnoot " : "Footnote "
			let link = context.noteLink(anchor: "GWNoteBody\(number)", name: prefix + name, runs: reference + text)
			return context.bookmarked(link, name: "GWNoteRef\(number)_\(index)")

		}
		if let image = run.image {
			if let part = context.addImage(image) {
				return imageRunXML(
					image,
					relationshipID: part.id,
					imageNumber: context.images.count,
					data: part.data,
					page: context.theme?.page
				)
			}
			var fallback = run
			fallback.image = nil
			fallback.text = image.alternativeText.map { "Image: \($0)" } ?? "Image"
			if let target = image.externalTarget,
				(target.lowercased().hasPrefix("http://")
					|| target.lowercased().hasPrefix("https://")) {
				fallback.hyperlink = target
			}
			return runXML(fallback, context: &context)
		}
		var properties = styleRunProperties(context.openingRunStyle, run: run)
		if let language = context.language { properties += "<w:lang w:val=\"\(xmlAttribute(language))\"/>" }
		let rPr = properties.isEmpty ? "" : "<w:rPr>\(properties)</w:rPr>"
		let pieces = run.text.components(separatedBy: "\n")
		let content = pieces.enumerated().map { offset, piece in
			let breakXML = offset == 0 ? "" : "<w:br/>"
			return "\(breakXML)<w:t xml:space=\"preserve\">\(xmlText(piece))</w:t>"
		}.joined()
		let runXML = "<w:r>\(rPr)\(content)</w:r>"
		if let bookmark = run.bookmark {
			return "<w:hyperlink w:anchor=\"\(xmlAttribute(bookmark))\" w:history=\"1\">\(runXML)</w:hyperlink>"
		}
		guard let rawTarget = run.hyperlink, let target = MarkdownRenderer.safeLinkDestination(rawTarget) else { return runXML }
		let id = context.hyperlinkID(for: target)
		return "<w:hyperlink r:id=\"\(id)\" w:history=\"1\">\(runXML)</w:hyperlink>"
	}

	private static func tableXML(
		_ table: WordTable,
		numberingIDs: [NumberingKey: Int],
		context: inout WritingContext
	) throws -> String {
		let previousInTable = context.inTable
		context.inTable = true
		defer { context.inTable = previousInTable }
		let rows = try table.rows.map { row in
			let rowProperties = row.isHeader ? "<w:trPr><w:tblHeader/></w:trPr>" : ""
			let cells = try row.cells.map { blocks in
				let body = try blocks.map {
					try blockXML($0, numberingIDs: numberingIDs, context: &context)
				}.joined()
				return "<w:tc><w:tcPr/>\(body.isEmpty ? "<w:p/>" : body)</w:tc>"
			}.joined()
			return "<w:tr>\(rowProperties)\(cells)</w:tr>"
		}.joined()
		return "<w:tbl><w:tblPr><w:tblStyle w:val=\"TableGrid\"/><w:tblW w:w=\"0\" w:type=\"auto\"/></w:tblPr><w:tblGrid/>\(rows)</w:tbl>"
	}

	private static func imageRunXML(
		_ image: WordImage,
		relationshipID: String,
		imageNumber: Int,
		data: Data,
		page: WordThemePage?
	) -> String {
		let size = imageSizeEMU(data: data, page: page)
		let alternativeText = image.isDecorative ? "" : image.alternativeText ?? ""
		let description = xmlAttribute(alternativeText)
		let decorative = image.isDecorative
			? "<a:extLst><a:ext uri=\"{C183D7F6-B498-43B3-948B-1728B52AA6E4}\"><adec:decorative val=\"1\"/></a:ext></a:extLst>"
			: ""
		return """
		<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="\(size.width)" cy="\(size.height)"/><wp:effectExtent l="0" t="0" r="0" b="0"/><wp:docPr id="\(imageNumber)" name="Picture \(imageNumber)" descr="\(description)">\(decorative)</wp:docPr><wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="\(imageNumber)" name="Picture \(imageNumber)" descr="\(description)"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="\(relationshipID)"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="\(size.width)" cy="\(size.height)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>
		"""
	}

	private static func imageSizeEMU(data: Data, page: WordThemePage?) -> (width: Int, height: Int) {
		let maximumWidth = ((page?.width ?? 612) - (page?.left ?? 72) - (page?.right ?? 72)) * 12_700
		let maximumHeight = ((page?.height ?? 792) - (page?.top ?? 72) - (page?.bottom ?? 72)) * 12_700
		guard let source = CGImageSourceCreateWithData(data as CFData, nil),
				let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
				let pixelWidth = properties[kCGImagePropertyPixelWidth] as? NSNumber,
				let pixelHeight = properties[kCGImagePropertyPixelHeight] as? NSNumber,
				pixelWidth.doubleValue > 0, pixelHeight.doubleValue > 0 else {
			return (Int(min(maximumWidth, 4_572_000)), Int(min(maximumHeight, 3_048_000)))
		}
		let naturalWidth = pixelWidth.doubleValue * 9_525
		let naturalHeight = pixelHeight.doubleValue * 9_525
		let scale = min(1, maximumWidth / naturalWidth, maximumHeight / naturalHeight)
		return (max(1, Int(naturalWidth * scale)), max(1, Int(naturalHeight * scale)))
	}

	private static func imageContentType(for ext: String) -> String {
		switch ext {
		case "jpg", "jpeg": return "image/jpeg"
		case "gif": return "image/gif"
		case "bmp": return "image/bmp"
		case "tif", "tiff": return "image/tiff"
		case "heic": return "image/heic"
		default: return "image/png"
		}
	}

	private static func collectNumberingKeys(_ blocks: [WordBlock]) throws -> [NumberingKey] {
		var keys: [NumberingKey] = []
		func add(_ key: NumberingKey) {
			if !keys.contains(key) { keys.append(key) }
		}
		for block in blocks {
			try Task.checkCancellation()
			switch block {
			case .paragraph(let paragraph):
				guard let list = paragraph.list else { continue }
				switch list.kind {
				case .bullet:
					add(NumberingKey(identifier: list.identifier, isBullet: true, start: 1))
				case .numbered(let start):
					add(NumberingKey(
						identifier: list.identifier,
						isBullet: false,
						start: start
					))
				}
			case .table(let table):
				for row in table.rows {
					for cell in row.cells {
						for key in try collectNumberingKeys(cell) { add(key) }
					}
				}
			}
		}
		return keys
	}

	private static func numberingXML(keys: [NumberingKey]) throws -> String {
		var abstracts = ""
		var instances = ""
		for (offset, key) in keys.enumerated() {
			try Task.checkCancellation()
			let id = offset + 1
			let levels = (0...8).map { level -> String in
				let indentation = 720 + level * 360
				if key.isBullet {
					return "<w:lvl w:ilvl=\"\(level)\"><w:start w:val=\"1\"/><w:numFmt w:val=\"bullet\"/><w:lvlText w:val=\"•\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:tabs><w:tab w:val=\"num\" w:pos=\"\(indentation)\"/></w:tabs><w:ind w:left=\"\(indentation)\" w:hanging=\"360\"/></w:pPr></w:lvl>"
				}
				return "<w:lvl w:ilvl=\"\(level)\"><w:start w:val=\"\(key.start)\"/><w:numFmt w:val=\"decimal\"/><w:lvlText w:val=\"%\(level + 1).\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:tabs><w:tab w:val=\"num\" w:pos=\"\(indentation)\"/></w:tabs><w:ind w:left=\"\(indentation)\" w:hanging=\"360\"/></w:pPr></w:lvl>"
			}.joined()
			abstracts += "<w:abstractNum w:abstractNumId=\"\(id)\"><w:multiLevelType w:val=\"multilevel\"/>\(levels)</w:abstractNum>"
			instances += "<w:num w:numId=\"\(id)\"><w:abstractNumId w:val=\"\(id)\"/></w:num>"
		}
		return xmlHeader + "<w:numbering xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\">\(abstracts)\(instances)</w:numbering>"
	}

	private static let xmlHeader = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"

	private static func contentTypesXML(images: [ImagePart]) -> String {
		var defaults: [String: String] = [:]
		for image in images {
			defaults[URL(fileURLWithPath: image.fileName).pathExtension.lowercased()]
				= image.contentType
		}
		let imageDefaults = defaults.keys.sorted().map { ext in
			"<Default Extension=\"\(xmlAttribute(ext))\" ContentType=\"\(xmlAttribute(defaults[ext] ?? "application/octet-stream"))\"/>"
		}.joined()
		return xmlHeader + """
		<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>\(imageDefaults)<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/><Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/></Types>
		"""
	}

	private static let packageRelationshipsXML = xmlHeader + """
	<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/></Relationships>
	"""

	private static func corePropertiesXML(title: String, language: String, author: String?) -> String {
		xmlHeader + "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><dc:title>\(xmlText(title))</dc:title><dc:creator>\(xmlText(author ?? "ghostWriter"))</dc:creator><dc:language>\(xmlText(language))</dc:language><cp:lastModifiedBy>ghostWriter</cp:lastModifiedBy></cp:coreProperties>"
	}

	private static let appPropertiesXML = xmlHeader + """
	<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><Application>ghostWriter</Application></Properties>
	"""

	private struct PageContentPart {
		var name: String
		var kind: String
		var first: Bool
		var xml: String
	}

	private static func pageContentParts(_ theme: WordExportTheme?, title: String, document: WordDocumentModel, date: Date) throws -> [PageContentPart] {
		var parts: [PageContentPart] = []
		var headings: [Int: String] = [:]
		for block in document.blocks {
			if case .paragraph(let paragraph) = block, let level = paragraph.headingLevel, headings[level] == nil {
				headings[level] = paragraph.runs.map(\.text).joined()
			}
		}
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.calendar = Calendar(identifier: .gregorian)
		formatter.timeZone = TimeZone(secondsFromGMT: 0)
		formatter.dateFormat = "yyyy-MM-dd"
		func textRun(_ text: String) -> String {
			"<w:r><w:t xml:space=\"preserve\">\(xmlText(text))</w:t></w:r>"
		}
		func field(_ instruction: String, cached: String) -> String {
			"<w:fldSimple w:instr=\"\(xmlAttribute(instruction))\" w:dirty=\"true\">\(textRun(cached))</w:fldSimple>"
		}
		for (kind, value) in [("header", theme?.header), ("footer", theme?.footer)] {
			guard let value else { continue }
			let tag = kind == "header" ? "hdr" : "ftr"
			var text = value.text.map(textRun) ?? ""
			if let template = value.template {
				text = try WordThemeTemplate.parts(template, path: "\(kind).template").map { part in
					switch part {
					case .text(let literal): return textRun(literal)
					case .field(let key):
						switch key {
						case "title": return textRun(theme?.metadata?.title ?? title)
						case "subtitle": return textRun(theme?.metadata?.subtitle ?? "")
						case "author": return textRun(theme?.metadata?.author ?? "")
						case "date": return textRun(formatter.string(from: date))
						case "pageNumber": return field(" PAGE ", cached: "1")
						case "heading1", "heading2":
							let level = key == "heading1" ? 1 : 2
							guard let cached = headings[level] else { return textRun("") }
							return field(" STYLEREF \"heading \(level)\" ", cached: cached)
						default: return "" // The parser rejects unsupported fields.
						}
					}
				}.joined()
			}
			let number = value.pageNumber == true ? "<w:fldSimple w:instr=\" PAGE \" w:dirty=\"true\"><w:r><w:t>1</w:t></w:r></w:fldSimple>" : ""
			let start = xmlHeader + "<w:\(tag) xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\">"
			let paragraph = "<w:p><w:pPr><w:jc w:val=\"\(value.alignment ?? "left")\"/></w:pPr>\(text)\(number)</w:p>"
			parts.append(PageContentPart(name: kind, kind: kind, first: false, xml: start + paragraph + "</w:\(tag)>"))
			if theme?.differentFirstPage == true {
				parts.append(PageContentPart(name: kind + "First", kind: kind, first: true, xml: start + "<w:p/></w:\(tag)>"))
			}
		}
		return parts
	}

	private static func pageXML(_ page: WordThemePage?, parts: [PageContentPart], differentFirstPage: Bool) -> String {
		func twips(_ value: Double) -> Int { Int((value * 20).rounded()) }
		let references = parts.map {
			"<w:\($0.kind)Reference w:type=\"\($0.first ? "first" : "default")\" r:id=\"rId\($0.name)\"/>"
		}.joined()
		return "<w:sectPr>\(references)<w:pgSz w:w=\"\(twips(page?.width ?? 612))\" w:h=\"\(twips(page?.height ?? 792))\"/><w:pgMar w:top=\"\(twips(page?.top ?? 72))\" w:right=\"\(twips(page?.right ?? 72))\" w:bottom=\"\(twips(page?.bottom ?? 72))\" w:left=\"\(twips(page?.left ?? 72))\" w:header=\"360\" w:footer=\"360\"/>\(differentFirstPage ? "<w:titlePg/>" : "")</w:sectPr>"
	}

	private static func styleRunProperties(_ style: WordThemeStyle?, run: WordRun? = nil, defaultSize: Double? = nil, defaultBold: Bool = false, defaultFont: String? = nil) -> String {
		// Keep direct formatting and theme properties in WordprocessingML order.
		var xml = run?.inlineCode == true ? "<w:rStyle w:val=\"HTMLCode\"/>" : ""
		if let font = style?.font ?? defaultFont {
			xml += "<w:rFonts w:ascii=\"\(xmlAttribute(font))\" w:hAnsi=\"\(xmlAttribute(font))\" w:eastAsia=\"\(xmlAttribute(font))\" w:cs=\"\(xmlAttribute(font))\"/>"
		}
		if run?.bold == true { xml += "<w:b/>" }
		else if let bold = style?.bold ?? (defaultBold ? true : nil) { xml += "<w:b w:val=\"\(bold ? 1 : 0)\"/>" }
		if run?.italic == true { xml += "<w:i/>" }
		else if let italic = style?.italic { xml += "<w:i w:val=\"\(italic ? 1 : 0)\"/>" }
		if run?.strikethrough == true { xml += "<w:strike/>" }
		if let color = style?.color { xml += "<w:color w:val=\"\(color.uppercased())\"/>" }
		if let size = style?.size ?? defaultSize { xml += "<w:sz w:val=\"\(Int((size * 2).rounded()))\"/>" }
		if run?.underline == true { xml += "<w:u w:val=\"single\"/>" }
		return xml
	}

	private static func styleParagraphProperties(_ style: WordThemeStyle?, defaultLeftIndent: Double? = nil) -> String {
		var xml = ""
		if let value = style?.keepWithNext { xml += "<w:keepNext w:val=\"\(value ? 1 : 0)\"/>" }
		if let value = style?.keepLinesTogether { xml += "<w:keepLines w:val=\"\(value ? 1 : 0)\"/>" }
		if let value = style?.pageBreakBefore { xml += value ? "<w:pageBreakBefore/>" : "<w:pageBreakBefore w:val=\"0\"/>" }
		if let value = style?.widowControl { xml += "<w:widowControl w:val=\"\(value ? 1 : 0)\"/>" }
		var spacing = ""
		if let value = style?.spaceBefore { spacing += " w:before=\"\(Int((value * 20).rounded()))\"" }
		if let value = style?.spaceAfter { spacing += " w:after=\"\(Int((value * 20).rounded()))\"" }
		if let value = style?.lineSpacing { spacing += " w:line=\"\(Int((value * 240).rounded()))\" w:lineRule=\"auto\"" }
		if !spacing.isEmpty { xml += "<w:spacing\(spacing)/>" }
		var indentation = ""
		if let value = defaultLeftIndent { indentation += " w:left=\"\(Int((value * 20).rounded()))\"" }
		if let value = style?.firstLineIndent { indentation += " w:firstLine=\"\(Int((value * 20).rounded()))\"" }
		if !indentation.isEmpty { xml += "<w:ind\(indentation)/>" }
		if let alignment = style?.alignment { xml += "<w:jc w:val=\"\(alignment == "justify" ? "both" : alignment)\"/>" }
		return xml
	}

	private static func stylesXML(language: String, theme: WordExportTheme?) -> String {
		var xml = xmlHeader + "<w:styles xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:docDefaults><w:rPrDefault><w:rPr><w:sz w:val=\"22\"/><w:lang w:val=\"\(xmlAttribute(language))\"/></w:rPr></w:rPrDefault></w:docDefaults>"
		func style(_ id: String, name: String, type: String = "paragraph", value: WordThemeStyle?, pPr: String = "", defaultSize: Double? = nil, bold: Bool = false, font: String? = nil, tableProperties: String = "") -> String {
			let isNormal = id == "Normal"
			let basedOn = type == "paragraph" && !isNormal ? "<w:basedOn w:val=\"Normal\"/>" : ""
			let defaultAttribute = isNormal ? " w:default=\"1\"" : ""
			let paragraph = type == "character" ? "" : styleParagraphProperties(value, defaultLeftIndent: id == "Quote" ? 36 : nil) + pPr
			let run = styleRunProperties(value, defaultSize: defaultSize, defaultBold: bold, defaultFont: font)
			return "<w:style w:type=\"\(type)\"\(defaultAttribute) w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/>\(basedOn)\(paragraph.isEmpty ? "" : "<w:pPr>" + paragraph + "</w:pPr>")\(run.isEmpty ? "" : "<w:rPr>" + run + "</w:rPr>")\(tableProperties)</w:style>"
		}
		xml += style("Normal", name: "Normal", value: theme?.body)
		if theme?.tableOfContents != nil {
			xml += style("TOCHeading", name: "TOC Heading", value: WordThemeStyle(size: 16, bold: true, firstLineIndent: 0, keepWithNext: true), pPr: "<w:outlineLvl w:val=\"1\"/>")
			for level in 1...6 {
				xml += style("TOC\(level)", name: "toc \(level)", value: WordThemeStyle(), pPr: "<w:tabs><w:tab w:val=\"right\" w:leader=\"dot\" w:pos=\"\(Int(((theme?.page?.width ?? 612) - (theme?.page?.left ?? 72) - (theme?.page?.right ?? 72)) * 20))\"/></w:tabs><w:ind w:left=\"\((level - 1) * 240)\" w:firstLine=\"0\"/>")
			}
		}
		for level in 1...6 {
			let defaultSize: Double? = [1: 16.0, 2: 14.0, 3: 13.0][level]
			xml += style("Heading\(level)", name: "heading \(level)", value: theme?.headings?[String(level)], pPr: "<w:outlineLvl w:val=\"\(level - 1)\"/>", defaultSize: defaultSize, bold: true)
		}
		xml += style("Quote", name: "Quote", value: theme?.quote)
		xml += style("HTMLPreformatted", name: "HTML Preformatted", value: theme?.code, font: "Courier New")
		xml += style("HTMLCode", name: "HTML Code", type: "character", value: theme?.code, font: "Courier New")
		if let list = theme?.list { xml += style("ListParagraph", name: "List Paragraph", value: list) }
		let borders = ["top", "left", "bottom", "right", "insideH", "insideV"].map { "<w:\($0) w:val=\"single\" w:sz=\"4\" w:color=\"auto\"/>" }.joined()
		xml += style("TableGrid", name: "Table Grid", type: "table", value: theme?.table, tableProperties: "<w:tblPr><w:tblBorders>\(borders)</w:tblBorders></w:tblPr>")
		return xml + "</w:styles>"
	}

	private static func data(_ string: String) -> Data { Data(string.utf8) }

	private static func xmlText(_ string: String) -> String {
		string
			.replacingOccurrences(of: "&", with: "&amp;")
			.replacingOccurrences(of: "<", with: "&lt;")
			.replacingOccurrences(of: ">", with: "&gt;")
	}

	private static func xmlAttribute(_ string: String) -> String {
		xmlText(string)
			.replacingOccurrences(of: "\"", with: "&quot;")
			.replacingOccurrences(of: "'", with: "&apos;")
	}
}
