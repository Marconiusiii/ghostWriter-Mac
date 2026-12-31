//
//  PowerPointWriter.swift
//  ghostWriterMac
//
//  Converts the shared semantic Markdown model into a native PresentationML
//  deck. Level 2 headings divide slides; the first top-level thematic break in
//  a slide divides visible content from that slide's speaker notes.
//

import Foundation
import ImageIO
import CoreText

nonisolated enum PowerPointWriter {
	private static let xmlHeader = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
	private static let notesWidth = 6_858_000
	private static let notesHeight = 9_144_000

	private struct Deck {
		var title: String
		var titleContent: [ExportBlock]
		var titleNotes: [ExportBlock]
		var slides: [Slide]
		var metadataTitle: String?
		var destinations: [String: Int] = [:]
	}

	private struct Slide {
		var title: [ExportInline]
		var content: [ExportBlock]
		var notes: [ExportBlock]
		var language: String?
		var startsChapter = false
	}

	private struct TextRun {
		var text: String
		var bold = false
		var italic = false
		var underline = false
		var strikethrough = false
		var code = false
		var hyperlink: String?
	}

	private final class ListMarkers {
		let labels: [String]
		var hangingIndent: Int?
		init(_ list: ExportList) {
			labels = list.isOrdered ? list.items.indices.map { "\(max(1, list.start) + $0)." } : ["•"]
		}
	}

	private struct Paragraph {
		enum Marker {
			case none
			case bullet
			case numbered(start: Int?)
		}

		var runs: [TextRun]
		var level = 0
		var marker: Marker = .none
		var listMarkers: ListMarkers?
		var listHangingIndent = 228_600
		var listLeftMargin = 457_200
		var fontSize = 2400
		var color = "dk1"
		var bold = false
		var code = false
		var alignment: String? = nil
		var spacingAfter = 700
		var linkColor = "hlink"
		var role = PresentationText.body
		var italic = false
		var linePercent = 100

		func styled(_ style: PresentationStyle, as role: PresentationText) -> Paragraph {
			let type = style[role]
			var result = self
			result.role = role
			result.fontSize = type.size * 100
			result.bold = bold || type.bold
			result.italic = type.italic
			result.alignment = type.alignment.xml
			result.linePercent = type.linePercent
			result.spacingAfter = spacingAfter == 0 ? 0 : style.layout.gap * 100
			return result
		}

		var markerIsNone: Bool {
			if case .none = marker { return true }
			return false
		}
	}

	private enum SlideContent {
		case text([Paragraph])
		case table(ExportTable)
	}

	private typealias Frame = (x: Int, y: Int, width: Int, height: Int)

	private struct TableLayout {
		var cells: [[Paragraph]]
		var widths: [Int]
		var heights: [Int]
		var hasHeader: Bool
	}

	private struct Relationship {
		var id: String
		var type: String
		var target: String
		var external = false
	}

	private struct MediaPart {
		var fileName: String
		var data: Data
		var mediaType: String
	}

	private struct PreparedImage {
		var image: ExportImage
		var data: Data
		var mediaType: String
		var fileExtension: String
		var ratio: Double
	}

	private final class FontMeasurements {
		private struct Key: Hashable {
			let role: PresentationText
			let size: Int
			let bold: Bool
			let italic: Bool
		}

		let style: PresentationStyle
		private var fonts: [Key: CTFont] = [:]

		init(style: PresentationStyle) { self.style = style }

		func font(size: Int, bold: Bool, italic: Bool, role: PresentationText) throws -> CTFont {
			let key = Key(role: role, size: size, bold: bold, italic: italic)
			if let cached = fonts[key] { return cached }
			let type = style[role]
			let fallback = type.fallback?.rawValue ?? (role == .code ? "Courier New" : "Arial")
			let points = CGFloat(size) / 100
			guard let font = PresentationType.font(type.family, size: points, bold: bold, italic: italic)
				?? PresentationType.font(fallback, size: points, bold: bold, italic: italic) else {
				throw PowerPointExportError.fontUnavailable(type.family)
			}
			fonts[key] = font
			return font
		}
	}

	private struct SlideContext {
		let measurements: FontMeasurements
		var relationships: [Relationship] = []
		var media: [MediaPart] = []
		var nextRelationship = 10
		var destinations: [String: Int] = [:]

		mutating func addHyperlink(_ target: String) -> String {
			let id = "rId\(nextRelationship)"
			nextRelationship += 1
			let slide = destinations[target]
			let kind = slide == nil ? "hyperlink" : "slide"
			relationships.append(Relationship(
				id: id,
				type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/\(kind)",
				target: slide.map { "slide\($0).xml" } ?? target,
				external: slide == nil
			))
			return id
		}

		mutating func addImage(
			_ image: PreparedImage,
			mediaNumber: Int
		) -> (id: String, ratio: Double) {
			let part = MediaPart(
				fileName: "image\(mediaNumber).\(image.fileExtension)",
				data: image.data,
				mediaType: image.mediaType
			)
			let id = "rId\(nextRelationship)"
			nextRelationship += 1
			relationships.append(Relationship(
				id: id,
				type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/image",
				target: "../media/\(part.fileName)"
			))
			media.append(part)
			return (id, image.ratio)
		}
	}

	struct Presentation {
		private let deck: Deck
		let style: PresentationStyle
		let language: String

		init(title: String, document: ExportDocument, style: PresentationStyle, language: String) {
			deck = compilationDeck(title: title, document: document)
			self.style = style
			self.language = language
		}

		var sources: [String] {
			collectImages(in: deck.titleContent + deck.slides.flatMap(\.content)).map(\.source)
		}

		func data(images: [String: PowerPointImageLoader.Image]) throws -> Data {
			try write(deck: deck, style: style.resolvedFonts(),
				documentLanguage: language, resolvedImages: images)
		}
	}

	private static func write(
		deck: Deck,
		style: PresentationStyle,
		documentLanguage: String,
		resolvedImages: [String: PowerPointImageLoader.Image]
	) throws -> Data {
		let measurements = FontMeasurements(style: style)
		let allSlides = [Slide(
			title: [.text(deck.title)],
			content: deck.titleContent,
			notes: deck.titleNotes
		)] + deck.slides
		let noteSlideNumbers = allSlides.enumerated().compactMap {
			$0.element.notes.isEmpty ? nil : $0.offset + 1
		}

		var entries = baseEntries(
			title: deck.metadataTitle ?? deck.title,
			slideCount: allSlides.count,
			notesCount: noteSlideNumbers.count,
			style: style,
			language: documentLanguage
		)
		var mediaNumber = 1
		var allMedia: [MediaPart] = []

		for (offset, slide) in allSlides.enumerated() {
			try Task.checkCancellation()
			let number = offset + 1
			let isTitleSlide = number == 1 || slide.startsChapter
			let language = slide.language ?? documentLanguage
			var context = SlideContext(measurements: measurements, destinations: deck.destinations)
			let images = prepareImages(
				collectImages(in: slide.content),
				resolvedImages: resolvedImages
			)
			if images.count > 4 {
				throw PowerPointExportError.tooManyImages(slide.title.plainText)
			}
			let content = styledContent(slide.content, language: language, style: style, subtitle: isTitleSlide)
			let hasTables = content.contains { if case .table = $0 { return true }; return false }
			let paragraphs = content.flatMap { item -> [Paragraph] in
				if case .text(let paragraphs) = item { return paragraphs }
				return []
			}
			let built = try slideXML(
				slide: slide,
				paragraphs: paragraphs,
				tableContent: hasTables ? content : nil,
				images: images,
				isTitleSlide: isTitleSlide,
				language: language,
				mediaNumber: &mediaNumber,
				context: &context
			)
			entries["ppt/slides/slide\(number).xml"] = data(built)

			var fixedRelationships = [Relationship(
				id: "rId1",
				type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout",
				target: isTitleSlide ? "../slideLayouts/slideLayout1.xml" : "../slideLayouts/slideLayout2.xml"
			)]
			if !slide.notes.isEmpty {
				fixedRelationships.append(Relationship(
					id: "rId2",
					type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide",
					target: "../notesSlides/notesSlide\(number).xml"
				))
				entries["ppt/notesSlides/notesSlide\(number).xml"] = data(
					try notesSlideXML(blocks: slide.notes, language: language, measurements: measurements)
				)
				entries["ppt/notesSlides/_rels/notesSlide\(number).xml.rels"] = data(
					relationshipsXML([
						Relationship(
							id: "rId1",
							type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesMaster",
							target: "../notesMasters/notesMaster1.xml"
						),
						Relationship(
							id: "rId2",
							type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide",
							target: "../slides/slide\(number).xml"
						)
					])
				)
			}
			entries["ppt/slides/_rels/slide\(number).xml.rels"] = data(
				relationshipsXML(fixedRelationships + context.relationships)
			)
			for media in context.media {
				entries["ppt/media/\(media.fileName)"] = media.data
				allMedia.append(media)
			}
		}

		entries["[Content_Types].xml"] = data(contentTypesXML(
			slideCount: allSlides.count,
			noteSlideNumbers: noteSlideNumbers,
			media: allMedia
		))
		return try PowerPointPackage.create(entries: entries)
	}

	// MARK: - Markdown to slides

	private static func compilationDeck(title: String, document: ExportDocument) -> Deck {
		guard !document.compilationSections.isEmpty else { return makeDeck(title: title, document: document) }
		var slides = [Slide]()
		var destinations = [String: Int]()
		var heading = 0
		for (index, section) in document.compilationSections.enumerated() {
			let blocks = Array(document.blocks[section.start..<section.end])
			let part = makeDeck(title: section.title, document: ExportDocument(blocks: blocks))
			var number = slides.count + 1
			destinations["#document-\(index + 1)"] = number
			// Only top-level H2s start slides. Nested headings target the slide containing them.
			for block in blocks {
				if case .heading(2, _) = block { number += 1 }
				for _ in ExportDocument(blocks: [block]).headings() {
					heading += 1
					destinations["#heading-\(heading)"] = number
				}
			}
			slides.append(Slide(title: [.text(part.title)], content: part.titleContent,
				notes: part.titleNotes, language: section.language, startsChapter: true))
			for var slide in part.slides {
				slide.language = section.language
				slides.append(slide)
			}
		}
		let first = slides[0]
		return Deck(title: first.title.plainText, titleContent: first.content, titleNotes: first.notes,
			slides: Array(slides.dropFirst()), metadataTitle: title, destinations: destinations)
	}

	private static func makeDeck(title: String, document: ExportDocument) -> Deck {
		var deckTitle = title.isEmpty ? String(localized: "Presentation") : title
		var titleContent: [ExportBlock] = []
		var titleNotes: [ExportBlock] = []
		var titleInNotes = false
		var slides: [Slide] = []
		var current: Slide?
		var currentInNotes = false
		var acceptedDocumentTitle = false

		func finishCurrent() {
			if let current { slides.append(current) }
			current = nil
			currentInNotes = false
		}

		for block in document.blocks {
			if case .heading(let level, let content) = block, level == 2 {
				finishCurrent()
				current = Slide(title: content, content: [], notes: [])
				continue
			}

			if current == nil,
				case .heading(let level, let content) = block,
				level == 1,
				!acceptedDocumentTitle {
				let value = content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
				if !value.isEmpty { deckTitle = value }
				acceptedDocumentTitle = true
				continue
			}

			if current != nil {
				if case .thematicBreak = block, !currentInNotes {
					currentInNotes = true
				} else if currentInNotes {
					current?.notes.append(block)
				} else {
					current?.content.append(block)
				}
			} else if case .thematicBreak = block, !titleInNotes {
				titleInNotes = true
			} else if titleInNotes {
				titleNotes.append(block)
			} else {
				titleContent.append(block)
			}
		}
		finishCurrent()

		return Deck(
			title: deckTitle,
			titleContent: titleContent,
			titleNotes: titleNotes,
			slides: slides
		)
	}

	/// Keep tables as objects in the block stream. Notes still use paragraphs().
	private static func styledContent(_ blocks: [ExportBlock], language: String, style: PresentationStyle,
		subtitle: Bool) -> [SlideContent] {
		slideContent(from: blocks, language: language).map { item in
			guard case .text(let paragraphs) = item else { return item }
			return .text(paragraphs.map { source in
				var paragraph = source.styled(style, as: source.code ? .code : .body)
				if source.code { paragraph.color = "accent6" }
				else if source.color == "accent1" {
					paragraph.fontSize += source.fontSize - 2400
				} else if subtitle { paragraph.color = "dk2" }
				return paragraph
			})
		}
	}

	private static func slideContent(from blocks: [ExportBlock], language: String, level: Int = 0) -> [SlideContent] {
		var result: [SlideContent] = []
		var pendingParagraphs: [Paragraph] = []
		func append(_ content: SlideContent) {
			if case .text(let incoming) = content {
				pendingParagraphs.append(contentsOf: incoming)
				return
			}
			if !pendingParagraphs.isEmpty {
				result.append(.text(pendingParagraphs))
				pendingParagraphs = []
			}
			result.append(content)
		}
		for block in blocks {
			switch block {
			case .table(let table): append(.table(table))
			case .list(let list):
				let markers = ListMarkers(list)
				for (offset, item) in list.items.enumerated() {
					var runs = textRuns(item.content)
					if let state = item.taskState {
						runs.insert(TextRun(text: state.spokenPrefix(for: language) + " ", bold: true), at: 0)
					}
					append(.text([Paragraph(runs: runs, level: min(level, 8), marker: list.isOrdered
						? .numbered(start: offset == 0 ? list.start : nil) : .bullet, listMarkers: markers)]))
					for child in slideContent(from: item.children, language: language, level: level + 1) {
						append(child)
					}
				}
			case .blockQuote(let children):
				var quoted = slideContent(from: children, language: language, level: level)
				if let first = quoted.first, case .text(var paragraphs) = first, !paragraphs.isEmpty {
					paragraphs[0].runs.insert(TextRun(text: String(localized: "Quote: "), bold: true), at: 0)
					quoted[0] = .text(paragraphs)
				} else if !quoted.isEmpty {
					quoted.insert(.text([Paragraph(runs: [TextRun(text: String(localized: "Quote: "), bold: true)])]), at: 0)
				}
				for content in quoted { append(content) }
			default:
				var values = paragraphs(from: [block], language: language, level: level)
				if level > 0 { for index in values.indices { values[index].level = min(level, 8) } }
				append(.text(values))
			}
		}
		if !pendingParagraphs.isEmpty { result.append(.text(pendingParagraphs)) }
		return result
	}

	private static func paragraphs(
		from blocks: [ExportBlock],
		language: String,
		level: Int = 0
	) -> [Paragraph] {
		var result: [Paragraph] = []
		for block in blocks {
			switch block {
			case .html(_, let fallback): result += paragraphs(from: fallback, language: language, level: level)
			case .heading(let headingLevel, let content):
				result.append(Paragraph(
					runs: textRuns(content),
					level: max(0, headingLevel - 3),
					fontSize: headingLevel == 3 ? 2800 : 2400,
					color: "accent1",
					bold: true
				))
			case .paragraph(let content):
				let runs = textRuns(content)
				if !runs.allSatisfy({ $0.text.isEmpty }) {
					result.append(Paragraph(runs: runs))
				}
			case .list(let list):
				appendList(list, language: language, level: level, to: &result)
			case .table(let table):
				let headers = table.headers.map(\.plainText)
				if !headers.isEmpty {
					result.append(Paragraph(
						runs: [TextRun(text: headers.joined(separator: " | "), bold: true)],
						bold: true
					))
				}
				for row in table.rows {
					let cells = row.enumerated().map { index, value in
						let text = value.plainText
						guard index < headers.count, !headers[index].isEmpty else { return text }
						return "\(headers[index]): \(text)"
					}
					result.append(Paragraph(runs: [TextRun(text: cells.joined(separator: "; "))]))
				}
			case .blockQuote(let children):
				var quoted = paragraphs(from: children, language: language, level: level)
				if !quoted.isEmpty {
					quoted[0].runs.insert(TextRun(text: String(localized: "Quote: "), bold: true), at: 0)
				}
				result.append(contentsOf: quoted)
			case .codeBlock(let codeLanguage, let code):
				let prefix = codeLanguage.map { String(localized: "Code (\($0)):") + "\n" } ?? ""
				result.append(Paragraph(
					runs: [TextRun(text: prefix + code, code: true)],
					fontSize: 2000,
					code: true
				))
			case .thematicBreak:
				continue
			}
		}
		return result
	}

	private static func appendList(
		_ list: ExportList,
		language: String,
		level: Int,
		to paragraphs: inout [Paragraph]
	) {
		let markers = ListMarkers(list)
		for (offset, item) in list.items.enumerated() {
			var runs = textRuns(item.content)
			if let state = item.taskState {
				runs.insert(TextRun(
					text: state.spokenPrefix(for: language) + " ",
					bold: true
				), at: 0)
			}
			paragraphs.append(Paragraph(
				runs: runs,
				level: min(level, 8),
				marker: list.isOrdered
					? .numbered(start: offset == 0 ? list.start : nil)
					: .bullet,
				listMarkers: markers
			))
			for child in item.children {
				if case .list(let nested) = child {
					appendList(nested, language: language, level: level + 1, to: &paragraphs)
				} else {
					var children = self.paragraphs(from: [child], language: language, level: level + 1)
					for index in children.indices { children[index].level = min(level + 1, 8) }
					paragraphs.append(contentsOf: children)
				}
			}
		}
	}

	private static func textRuns(_ content: [ExportInline]) -> [TextRun] {
		var result: [TextRun] = []
		appendTextRuns(content, to: &result)
		return result
	}

	private static func appendTextRuns(
		_ content: [ExportInline],
		bold: Bool = false,
		italic: Bool = false,
		underline: Bool = false,
		strikethrough: Bool = false,
		hyperlink: String? = nil,
		to result: inout [TextRun]
	) {
		for item in content {
			switch item {
			case .html(_, let fallback): appendTextRuns(fallback, bold: bold, italic: italic, underline: underline, strikethrough: strikethrough, hyperlink: hyperlink, to: &result)
			case .text(let text):
				result.append(TextRun(
					text: text,
					bold: bold,
					italic: italic,
					underline: underline,
					strikethrough: strikethrough,
					hyperlink: hyperlink
				))
			case .emphasis(let children):
				appendTextRuns(children, bold: bold, italic: true, underline: underline, strikethrough: strikethrough, hyperlink: hyperlink, to: &result)
			case .strong(let children):
				appendTextRuns(children, bold: true, italic: italic, underline: underline, strikethrough: strikethrough, hyperlink: hyperlink, to: &result)
			case .strikethrough(let children):
				appendTextRuns(children, bold: bold, italic: italic, underline: underline, strikethrough: true, hyperlink: hyperlink, to: &result)
			case .underline(let children):
				appendTextRuns(children, bold: bold, italic: italic, underline: true, strikethrough: strikethrough, hyperlink: hyperlink, to: &result)
			case .code(let text):
				result.append(TextRun(
					text: text,
					bold: bold,
					italic: italic,
					underline: underline,
					strikethrough: strikethrough,
					code: true,
					hyperlink: hyperlink
				))
			case .link(let destination, let children):
				appendTextRuns(children, bold: bold, italic: italic, underline: true, strikethrough: strikethrough, hyperlink: destination, to: &result)
			case .image:
				continue
			case .footnote(let mark):
				result.append(TextRun(text: mark.text, bold: bold, italic: italic, underline: underline, strikethrough: strikethrough, hyperlink: hyperlink))
			case .lineBreak:
				result.append(TextRun(text: "\n", bold: bold, italic: italic, underline: underline, strikethrough: strikethrough, hyperlink: hyperlink))
			}
		}
	}

	private static func collectImages(in blocks: [ExportBlock]) -> [ExportImage] {
		var images: [ExportImage] = []
		func collect(_ inlines: [ExportInline]) {
			for inline in inlines {
				switch inline {
				case .image(let image): images.append(image)
				case .html(_, let children), .emphasis(let children), .strong(let children),
						.strikethrough(let children), .underline(let children),
						.link(_, let children): collect(children)
				case .text, .code, .footnote, .lineBreak: break
				}
			}
		}
		for block in blocks {
			switch block {
			case .heading(_, let content), .paragraph(let content): collect(content)
			case .list(let list):
				for item in list.items {
					collect(item.content)
					images.append(contentsOf: collectImages(in: item.children))
				}
			case .table(let table):
				for cell in table.headers { collect(cell) }
				for row in table.rows { for cell in row { collect(cell) } }
			case .html(_, let children), .blockQuote(let children): images.append(contentsOf: collectImages(in: children))
			case .codeBlock, .thematicBreak: break
			}
		}
		return images
	}

	private static func prepareImages(
		_ images: [ExportImage],
		resolvedImages: [String: PowerPointImageLoader.Image]
	) -> [PreparedImage] {
		images.compactMap { image in
			guard let resolved = resolvedImages[image.source] else { return nil }
			let fileExtension: String
			switch resolved.mediaType {
			case "image/jpeg": fileExtension = "jpg"
			case "image/png": fileExtension = "png"
			default: return nil
			}
			return PreparedImage(
				image: image,
				data: resolved.data,
				mediaType: resolved.mediaType,
				fileExtension: fileExtension,
				ratio: imageRatio(data: resolved.data, mediaType: resolved.mediaType)
			)
		}
	}

	// MARK: - Slides

	private static func slideXML(
		slide: Slide,
		paragraphs: [Paragraph],
		tableContent: [SlideContent]?,
		images: [PreparedImage],
		isTitleSlide: Bool,
		language: String,
		mediaNumber: inout Int,
		context: inout SlideContext
	) throws -> String {
		let paragraphs = try spacedLists(paragraphs, measurements: context.measurements)
		let hasText = !paragraphs.isEmpty || tableContent != nil
		let hasImages = !images.isEmpty
		let layout = context.measurements.style.layout
		let positions = context.measurements.style.frames(title: isTitleSlide, images: hasImages, text: hasText, table: tableContent != nil)
		let pictures = positions.pictures
		let pictureGap = layout.gap * 2 * 12_700
		let heading = titleParagraph(slide.title, isTitleSlide, context.measurements.style)
		let required: Int
		do {
			required = try measuredHeight(heading, width: positions.heading.width,
				title: slide.title.plainText, measurements: context.measurements)
		} catch PowerPointExportError.slideTooFull {
			throw PowerPointExportError.titleTooLong(slide.title.plainText)
		}
		let frames = try layout.fitTitle(required, named: slide.title.plainText, heading: positions.heading,
			body: positions.body, pictures: pictures, hasText: hasText, imageCount: images.count, pictureGap: pictureGap)
		let bodyPosition = frames.body
		var shapes = textShapeXML(
			paragraphs: [heading],
			position: frames.heading,
			placeholderType: isTitleSlide ? "ctrTitle" : "title",
			placeholderIndex: 0,
			name: isTitleSlide ? "Title" : "Slide title",
			language: language,
			context: &context
		)
		if let tableContent {
			shapes += try mixedContentXML(tableContent, position: bodyPosition,
				title: slide.title.plainText, isTitleSlide: isTitleSlide,
				language: language, context: &context)
		} else if hasText {
			let height = try paragraphs.reduce(0) {
				$0 + (try measuredHeight($1, width: bodyPosition.width,
					title: slide.title.plainText, measurements: context.measurements))
			}
			guard height <= bodyPosition.height else {
				throw PowerPointExportError.slideTooFull(slide.title.plainText)
			}
			shapes += textShapeXML(
				paragraphs: paragraphs,
				position: bodyPosition,
				placeholderType: isTitleSlide ? "subTitle" : "body",
				placeholderIndex: 1,
				name: isTitleSlide ? "Subtitle" : "Content",
				language: language,
				context: &context
			)
		}

		if hasImages {
			for (index, image) in images.enumerated() {
				let added = context.addImage(
					image,
					mediaNumber: mediaNumber
				)
				mediaNumber += 1
				let frame = layout.picture(in: frames.pictures, index: index, count: images.count, ratio: added.ratio)
				shapes += pictureXML(
					image: image.image,
					relationshipID: added.id,
					shapeID: 100 + index,
					position: frame
				)
			}
		}

		return xmlHeader + """
		<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:adec="http://schemas.microsoft.com/office/drawing/2017/decorative"><p:cSld><p:bg><p:bgPr><a:solidFill><a:schemeClr val="bg1"/></a:solidFill><a:effectLst/></p:bgPr></p:bg><p:spTree>\(groupShapeRoot)\(shapes)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>
		"""
	}

	private static func titleParagraph(_ content: [ExportInline], _ title: Bool, _ style: PresentationStyle) -> Paragraph {
		Paragraph(runs: textRuns(content), color: title ? "accent3" : "accent4", spacingAfter: 0)
			.styled(style, as: title ? .title : .heading)
	}

	private static func textShapeXML(
		paragraphs: [Paragraph],
		position: (x: Int, y: Int, width: Int, height: Int),
		placeholderType: String,
		placeholderIndex: Int,
		name: String,
		language: String,
		shapeID: Int? = nil,
		includePlaceholder: Bool = true,
		context: inout SlideContext
	) -> String {
		let paragraphXML = paragraphs.map {
			drawingParagraphXML($0, language: language, context: &context)
		}.joined()
		let placeholderIndexXML = placeholderIndex == 0 ? "" : " idx=\"\(placeholderIndex)\""
		let placeholder = includePlaceholder ? "<p:ph type=\"\(placeholderType)\"\(placeholderIndexXML)/>" : ""
		return """
		<p:sp><p:nvSpPr><p:cNvPr id="\(shapeID ?? placeholderIndex + 2)" name="\(xmlAttribute(name))"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr>\(placeholder)</p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="\(position.x)" y="\(position.y)"/><a:ext cx="\(position.width)" cy="\(position.height)"/></a:xfrm></p:spPr><p:txBody><a:bodyPr wrap="square" lIns="0" tIns="0" rIns="0" bIns="0" anchor="t"/><a:lstStyle/>\(paragraphXML)</p:txBody></p:sp>
		"""
	}

	private static func drawingParagraphXML(
		_ paragraph: Paragraph,
		language: String,
		context: inout SlideContext
	) -> String {
		let style = context.measurements.style
		let family = style[paragraph.role].family
		let reference = paragraph.role == .heading || paragraph.role == .title ? "+mj-lt" : "+mn-lt"
		let base = reference == "+mj-lt" ? style[.heading].family : style[.body].family
		let fontReference = base == family ? reference : xmlAttribute(family)
		let marker: String
		switch paragraph.marker {
		case .none: marker = "<a:buNone/>"
		case .bullet:
			marker = "<a:buSzPct val=\"100000\"/><a:buFontTx/><a:buChar char=\"•\"/>"
		case .numbered(let start):
			if let start {
				marker = "<a:buSzPct val=\"100000\"/><a:buFontTx/><a:buAutoNum type=\"arabicPeriod\" startAt=\"\(max(1, start))\"/>"
			} else {
				marker = "<a:buSzPct val=\"100000\"/><a:buFontTx/><a:buAutoNum type=\"arabicPeriod\"/>"
			}
		}
		let margin = listTextInset(paragraph)
		let indent = paragraph.markerIsNone ? 0 : -paragraph.listHangingIndent
		let alignment = paragraph.alignment.map { " algn=\"\($0)\"" } ?? ""
		let properties = "<a:pPr lvl=\"\(min(paragraph.level, 8))\" marL=\"\(margin)\" indent=\"\(indent)\" latinLnBrk=\"0\"\(alignment)><a:lnSpc><a:spcPct val=\"\(paragraph.linePercent * 1000)\"/></a:lnSpc><a:spcAft><a:spcPts val=\"\(paragraph.spacingAfter)\"/></a:spcAft>\(marker)</a:pPr>"
		let ordinaryTypeface = "<a:latin typeface=\"\(fontReference)\"/>"
			+ "<a:ea typeface=\"\(fontReference.replacingOccurrences(of: "-lt", with: "-ea"))\"/>"
			+ "<a:cs typeface=\"\(fontReference.replacingOccurrences(of: "-lt", with: "-cs"))\"/>"
		let runs = paragraph.runs.map { run -> String in
			var attributes = "lang=\"\(xmlAttribute(language))\" sz=\"\(paragraph.fontSize)\""
			attributes += " b=\"\(run.bold || paragraph.bold ? 1 : 0)\""
			if run.italic || paragraph.italic { attributes += " i=\"1\"" }
			if run.underline || run.hyperlink != nil { attributes += " u=\"sng\"" }
			if run.strikethrough { attributes += " strike=\"sngStrike\"" }
			// Markdown emphasis can require a face that the base family lacks.
			// Use the exact same font selected when this run was measured.
			let role: PresentationText = run.code ? .code : paragraph.role
			let face = try? context.measurements.font(size: paragraph.fontSize,
				bold: run.bold || paragraph.bold, italic: run.italic || paragraph.italic, role: role)
			let effective = face.map { CTFontCopyFamilyName($0) as String } ?? style[role].family
			let typeface = effective.caseInsensitiveCompare(family) == .orderedSame
				? ordinaryTypeface : "<a:latin typeface=\"\(xmlAttribute(effective))\"/>"
			let background = paragraph.code
				? "<a:highlight><a:srgbClr val=\"\(style[color: .codeBackground])\"/></a:highlight>" : ""
			let color = run.hyperlink == nil ? paragraph.color : paragraph.linkColor
			let hyperlinkXML: String
			if let rawTarget = run.hyperlink, let target = MarkdownRenderer.safeLinkDestination(rawTarget) {
				let action = context.destinations[target] == nil ? "" : " action=\"ppaction://hlinksldjump\""
				hyperlinkXML = "<a:hlinkClick r:id=\"\(context.addHyperlink(target))\"\(action)/>"
			} else {
				hyperlinkXML = ""
			}
			return "<a:r><a:rPr \(attributes)><a:solidFill><a:schemeClr val=\"\(color)\"/></a:solidFill>\(background)\(typeface)\(hyperlinkXML)</a:rPr><a:t>\(xmlText(run.text))</a:t></a:r>"
		}.joined()
		return "<a:p>\(properties)\(runs)<a:endParaRPr lang=\"\(xmlAttribute(language))\" sz=\"\(paragraph.fontSize)\"><a:solidFill><a:schemeClr val=\"\(paragraph.color)\"/></a:solidFill><a:latin typeface=\"\(fontReference)\"/></a:endParaRPr></a:p>"
	}

	// MARK: - Native tables and mixed content

	private static func mixedContentXML(
		_ content: [SlideContent], position: Frame, title: String, isTitleSlide: Bool,
		language: String, context: inout SlideContext
	) throws -> String {
		let allParagraphs = content.flatMap { item -> [Paragraph] in
			if case .text(let paragraphs) = item { return paragraphs }
			return []
		}
		let spaced = try spacedLists(allParagraphs, measurements: context.measurements)
		var paragraphOffset = 0
		var xml = ""
		var y = position.y
		var hasBodyPlaceholder = false
		var numbering: [Int: Int] = [:]
		// IDs 2 and 100... are reserved for the title and pictures.
		guard content.count < 97 else { throw PowerPointExportError.slideTooFull(title) }
		for (index, item) in content.enumerated() {
			let shapeID = index + 3
			if index > 0 { y += context.measurements.style.layout.gap * 2 * 12_700 }
			let height: Int
			switch item {
			case .text(var paragraphs):
				let count = paragraphs.count
				paragraphs = Array(spaced[paragraphOffset..<(paragraphOffset + count)])
				paragraphOffset += count
				// A table separates text shapes. Restart native numbering at the
				// correct value when a list continues in the following shape.
				var seenLevels = Set<Int>()
				for i in paragraphs.indices {
					if case .numbered(let start) = paragraphs[i].marker {
						let level = paragraphs[i].level
						let value = start ?? ((numbering[level] ?? 0) + 1)
						if seenLevels.insert(level).inserted {
							paragraphs[i].marker = .numbered(start: value)
						}
						numbering[level] = value
					}
				}
				height = try paragraphs.reduce(0) {
					$0 + (try measuredHeight($1, width: position.width, title: title, measurements: context.measurements))
				}
				guard height <= position.y + position.height - y else {
					throw PowerPointExportError.slideTooFull(title)
				}
				xml += textShapeXML(paragraphs: paragraphs,
					position: (position.x, y, position.width, height),
					placeholderType: isTitleSlide ? "subTitle" : "body", placeholderIndex: 1,
					name: "Content \(index + 1)", language: language, shapeID: shapeID,
					includePlaceholder: !hasBodyPlaceholder, context: &context)
				hasBodyPlaceholder = true
			case .table(let table):
				let layout = try layoutTable(table, width: position.width, title: title, measurements: context.measurements)
				height = layout.heights.reduce(0, +)
				guard height <= position.y + position.height - y else {
					throw PowerPointExportError.slideTooFull(title)
				}
				xml += tableXML(layout, position: (position.x, y, position.width, height),
					shapeID: shapeID, language: language, context: &context)
			}
			y += height
		}
		return xml
	}

	private static func listTextInset(_ paragraph: Paragraph) -> Int {
		paragraph.markerIsNone ? 0 : paragraph.listLeftMargin
	}

	/// Reserve the widest native marker plus half an em of separation for the
	/// entire source list. Store the result for both XML and text-fit checks.
	private static func spacedLists(_ paragraphs: [Paragraph], measurements: FontMeasurements) throws -> [Paragraph] {
		let measured = try paragraphs.map { original in
			guard !original.markerIsNone else { return original }
			var paragraph = original
			guard let markers = paragraph.listMarkers else { return paragraph }
			if let cached = markers.hangingIndent {
				paragraph.listHangingIndent = cached
				return paragraph
			}
			var widest: Double = 0
			// Size the marker using the selected list font.
			let font = try measurements.font(size: paragraph.fontSize, bold: paragraph.bold,
				italic: paragraph.italic, role: paragraph.role)
			for marker in markers.labels {
				let string = NSAttributedString(string: marker,
					attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
				widest = max(widest, CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), nil, nil, nil))
			}
			let gap = max(6, Double(paragraph.fontSize) / 200)
			paragraph.listHangingIndent = Int(ceil((widest + gap) * 12_700))
			markers.hangingIndent = paragraph.listHangingIndent
			return paragraph
		}
		// A child list must stay visibly indented even when its parent has
		// wider, multiple-digit numbering.
		let levelStride = max(365_760, measured.filter { !$0.markerIsNone }.map(\.listHangingIndent).max() ?? 0)
		return measured.map { original in
			var paragraph = original
			paragraph.listLeftMargin = 228_600 + paragraph.level * levelStride + paragraph.listHangingIndent
			return paragraph
		}
	}

	/// Measure the actual fonts, including emphasis and explicit newlines.
	/// Extra leading allows for differences between Core Text and Office.
	private static func attributedText(_ paragraph: Paragraph, measurements: FontMeasurements) throws -> NSAttributedString {
		let result = NSMutableAttributedString(string: "")
		for run in paragraph.runs {
			let font = try measurements.font(size: paragraph.fontSize,
				bold: run.bold || paragraph.bold, italic: run.italic || paragraph.italic,
				role: run.code ? .code : paragraph.role)
			result.append(NSAttributedString(string: run.text,
				attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
		}
		return result
	}

	private static func measuredHeight(_ paragraph: Paragraph, width: Int, title: String, measurements: FontMeasurements) throws -> Int {
		let inset = listTextInset(paragraph)
		let available = CGFloat(width - inset) / 12_700 - 4
		guard available >= 24, paragraph.runs.reduce(0, { $0 + $1.text.count }) <= 10_000 else {
			throw PowerPointExportError.slideTooFull(title)
		}
		let attributed = try attributedText(paragraph, measurements: measurements)
		let framesetter = CTFramesetterCreateWithAttributedString(attributed)
		var fitted = CFRange()
		let size = CTFramesetterSuggestFrameSizeWithConstraints(framesetter,
			CFRange(location: 0, length: 0), nil, CGSize(width: available, height: 10_000), &fitted)
		guard fitted.length == attributed.length else { throw PowerPointExportError.slideTooFull(title) }
		let height = max(CGFloat(paragraph.fontSize) / 100 * 1.25, ceil(size.height * 1.2)) * CGFloat(paragraph.linePercent) / 100
			+ CGFloat(paragraph.spacingAfter) / 100 + 4
		return Int(ceil(height * 12_700))
	}

	private static func layoutTable(_ table: ExportTable, width: Int, title: String, measurements: FontMeasurements) throws -> TableLayout {
		let columns = table.columnCount
		let minimumWidth = max(72, measurements.style[.table].size * 3 + 24) * 12_700
		let rows = (table.headers.isEmpty ? [] : [table.headers]) + table.rows
		guard columns > 0, columns <= width / minimumWidth, !rows.isEmpty, rows.count <= 40 else {
			throw PowerPointExportError.slideTooFull(title)
		}
		let cells = rows.enumerated().map { rowIndex, row in
			(0..<columns).map { column in
				let isHeader = !table.headers.isEmpty && rowIndex == 0
				var paragraph = Paragraph(runs: textRuns(column < row.count ? row[column] : []),
					bold: isHeader).styled(measurements.style, as: .table)
				switch table.alignment(forColumn: column) {
				case .natural: break
				case .leading: paragraph.alignment = "l"
				case .center: paragraph.alignment = "ctr"
				case .trailing: paragraph.alignment = "r"
				}
				paragraph.spacingAfter = 0
				// Header links use the same tested high-contrast text pairing;
				// the underline still identifies the hyperlink.
				if isHeader {
					paragraph.linkColor = "accent5"
					paragraph.color = "accent5"
				}
				return paragraph
			}
		}
		var preferences = Array(repeating: Double(minimumWidth), count: columns)
		for row in cells {
			for (column, paragraph) in row.enumerated() {
				guard paragraph.runs.reduce(0, { $0 + $1.text.count }) <= 10_000 else {
					throw PowerPointExportError.slideTooFull(title)
				}
				let line = CTLineCreateWithAttributedString(try attributedText(paragraph, measurements: measurements))
				let naturalWidth = (CTLineGetTypographicBounds(line, nil, nil, nil) + 24) * 12_700
				preferences[column] = max(preferences[column], min(3_810_000, naturalWidth))
			}
		}
		let spare = width - columns * minimumWidth
		let totalPreference = preferences.reduce(0, +)
		var widths = preferences.map { minimumWidth + Int(Double(spare) * $0 / totalPreference) }
		widths[columns - 1] += width - widths.reduce(0, +)
		let heights = try cells.map { row in
			try row.enumerated().map { column, paragraph in
				try measuredHeight(paragraph, width: widths[column] - 243_840, title: title, measurements: measurements) + 182_880
			}.max() ?? 0
		}
		return TableLayout(cells: cells, widths: widths, heights: heights, hasHeader: !table.headers.isEmpty)
	}

	private static func tableXML(
		_ table: TableLayout, position: Frame, shapeID: Int,
		language: String, context: inout SlideContext
	) -> String {
		let grid = table.widths.map { "<a:gridCol w=\"\($0)\"/>" }.joined()
		let borders = ["lnL", "lnR", "lnT", "lnB"].map {
			"<a:\($0) w=\"12700\"><a:solidFill><a:schemeClr val=\"accent2\"/></a:solidFill><a:prstDash val=\"solid\"/></a:\($0)>"
		}.joined()
		var rows = ""
		for (index, row) in table.cells.enumerated() {
			let fill = table.hasHeader && index == 0 ? "lt2" : "bg1"
			let cells = row.map { paragraph in
				let text = drawingParagraphXML(paragraph, language: language, context: &context)
				return "<a:tc><a:txBody><a:bodyPr wrap=\"square\"/><a:lstStyle/>\(text)</a:txBody><a:tcPr marL=\"121920\" marR=\"121920\" marT=\"91440\" marB=\"91440\" anchor=\"t\">\(borders)<a:solidFill><a:schemeClr val=\"\(fill)\"/></a:solidFill></a:tcPr></a:tc>"
			}.joined()
			rows += "<a:tr h=\"\(table.heights[index])\">\(cells)</a:tr>"
		}
		return """
		<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="\(shapeID)" name="Table \(shapeID)"/><p:cNvGraphicFramePr><a:graphicFrameLocks noGrp="1"/></p:cNvGraphicFramePr><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x="\(position.x)" y="\(position.y)"/><a:ext cx="\(position.width)" cy="\(position.height)"/></p:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl><a:tblPr firstRow="\(table.hasHeader ? 1 : 0)" bandRow="0"><a:tableStyleId>{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}</a:tableStyleId></a:tblPr><a:tblGrid>\(grid)</a:tblGrid>\(rows)</a:tbl></a:graphicData></a:graphic></p:graphicFrame>
		"""
	}

	private static func pictureXML(
		image: ExportImage,
		relationshipID: String,
		shapeID: Int,
		position: (x: Int, y: Int, width: Int, height: Int)
	) -> String {
		let description = image.alternativeText ?? ""
		let decorative = image.isDecorative
			? "<a:extLst><a:ext uri=\"{C183D7F6-B498-43B3-948B-1728B52AA6E4}\"><adec:decorative val=\"1\"/></a:ext></a:extLst>"
			: ""
		return """
		<p:pic><p:nvPicPr><p:cNvPr id="\(shapeID)" name="Picture \(shapeID)" descr="\(xmlAttribute(description))">\(decorative)</p:cNvPr><p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed="\(relationshipID)"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x="\(position.x)" y="\(position.y)"/><a:ext cx="\(position.width)" cy="\(position.height)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:ln><a:solidFill><a:schemeClr val="accent2"/></a:solidFill></a:ln></p:spPr></p:pic>
		"""
	}

	// MARK: - Notes

	private static func notesSlideXML(blocks: [ExportBlock], language: String, measurements: FontMeasurements) throws -> String {
		var context = SlideContext(measurements: measurements)
		let notes = try paragraphs(from: blocks, language: language).map { paragraph in
			var value = Paragraph(runs: [TextRun(text: paragraph.runs.map(\.text).joined())], spacingAfter: 0)
			value = value.styled(measurements.style, as: .notes)
			_ = try attributedText(value, measurements: measurements)
			return drawingParagraphXML(value, language: language, context: &context)
		}.joined()
		let slideImage = notesPlaceholderXML(id: 2, name: "Slide image", type: "sldImg", index: 2)
		let notesBody = """
		<p:sp><p:nvSpPr><p:cNvPr id="3" name="Notes body"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="body" idx="3"/></p:nvPr></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>\(notes)</p:txBody></p:sp>
		"""
		let slideNumber = notesPlaceholderXML(id: 4, name: "Slide number", type: "sldNum", index: 5)
		return xmlHeader + """
		<p:notes xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree>\(groupShapeRoot)\(slideImage)\(notesBody)\(slideNumber)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>
		"""
	}

	// MARK: - Package parts

	private static func baseEntries(
		title: String,
		slideCount: Int,
		notesCount: Int,
		style: PresentationStyle,
		language: String
	) -> [String: Data] {
		let hasNotes = notesCount > 0
		var entries: [String: Data] = [
			"_rels/.rels": data(packageRelationshipsXML),
			"docProps/core.xml": data(corePropertiesXML(title: title, language: language)),
			"docProps/app.xml": data(appPropertiesXML(
				slideCount: slideCount,
				notesCount: notesCount
			)),
			"ppt/presentation.xml": data(presentationXML(
				layout: style.layout,
				slideCount: slideCount,
				hasNotes: hasNotes
			)),
			"ppt/_rels/presentation.xml.rels": data(presentationRelationshipsXML(
				slideCount: slideCount,
				hasNotes: hasNotes
			)),
			"ppt/presProps.xml": data(presentationPropertiesXML),
			"ppt/viewProps.xml": data(viewPropertiesXML),
			"ppt/tableStyles.xml": data(tableStylesXML),
			"ppt/theme/theme1.xml": data(themeXML(style)),
			"ppt/slideMasters/slideMaster1.xml": data(slideMasterXML(style)),
			"ppt/slideMasters/_rels/slideMaster1.xml.rels": data(slideMasterRelationshipsXML),
			"ppt/slideLayouts/slideLayout1.xml": data(slideLayoutXML(style: style, isTitle: true)),
			"ppt/slideLayouts/slideLayout2.xml": data(slideLayoutXML(style: style, isTitle: false)),
			"ppt/slideLayouts/_rels/slideLayout1.xml.rels": data(slideLayoutRelationshipsXML),
			"ppt/slideLayouts/_rels/slideLayout2.xml.rels": data(slideLayoutRelationshipsXML)
		]
		if hasNotes {
			entries["ppt/notesMasters/notesMaster1.xml"] = data(
				notesMasterXML(language: language, style: style)
			)
			entries["ppt/notesMasters/_rels/notesMaster1.xml.rels"] = data(
				notesMasterRelationshipsXML
			)
		}
		return entries
	}

	private static func presentationXML(layout: PresentationLayout, slideCount: Int, hasNotes: Bool) -> String {
		let slides = (1...slideCount).map { number in
			"<p:sldId id=\"\(255 + number)\" r:id=\"rId\(number + 1)\"/>"
		}.joined()
		let notesMaster = hasNotes
			? "<p:notesMasterIdLst><p:notesMasterId r:id=\"rId\(slideCount + 2)\"/></p:notesMasterIdLst>"
			: ""
		return xmlHeader + """
		<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>\(notesMaster)<p:sldIdLst>\(slides)</p:sldIdLst><p:sldSz cx="\(layout.width)" cy="\(layout.height)"/><p:notesSz cx="\(notesWidth)" cy="\(notesHeight)"/>\(defaultTextStyleXML)</p:presentation>
		"""
	}

	private static func presentationRelationshipsXML(slideCount: Int, hasNotes: Bool) -> String {
		var relationships = [Relationship(
			id: "rId1",
			type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster",
			target: "slideMasters/slideMaster1.xml"
		)]
		relationships += (1...slideCount).map { number in
			Relationship(id: "rId\(number + 1)", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide", target: "slides/slide\(number).xml")
		}
		var nextRelationship = slideCount + 2
		if hasNotes {
			relationships.append(Relationship(
				id: "rId\(nextRelationship)",
				type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesMaster",
				target: "notesMasters/notesMaster1.xml"
			))
			nextRelationship += 1
		}
		relationships += [
			Relationship(id: "rId\(nextRelationship)", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/presProps", target: "presProps.xml"),
			Relationship(id: "rId\(nextRelationship + 1)", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/viewProps", target: "viewProps.xml"),
			Relationship(id: "rId\(nextRelationship + 2)", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme", target: "theme/theme1.xml"),
			Relationship(id: "rId\(nextRelationship + 3)", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/tableStyles", target: "tableStyles.xml")
		]
		return relationshipsXML(relationships)
	}

	private static func slideMasterXML(_ style: PresentationStyle) -> String {
		xmlHeader + """
		<p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld name="ghostWriter"><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg><p:spTree>\(groupShapeRoot)</p:spTree></p:cSld><p:clrMap accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" bg1="lt1" bg2="lt2" folHlink="folHlink" hlink="hlink" tx1="dk1" tx2="dk2"/><p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/><p:sldLayoutId id="2147483650" r:id="rId2"/></p:sldLayoutIdLst><p:hf hdr="0" ftr="0" dt="0" sldNum="0"/><p:txStyles><p:titleStyle>\(textStyleLevels(fontSize: style[.heading].size * 100, color: "accent4", bold: style[.heading].bold, heading: true))</p:titleStyle><p:bodyStyle>\(textStyleLevels(fontSize: style[.body].size * 100, color: "tx1", bulletIndent: true))</p:bodyStyle><p:otherStyle><a:defPPr><a:defRPr lang="en-US" sz="2400"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:defRPr></a:defPPr>\(textStyleLevels(fontSize: style[.body].size * 100, color: "tx1"))</p:otherStyle></p:txStyles></p:sldMaster>
		"""
	}

	private static let slideMasterRelationshipsXML = relationshipsXML([
		Relationship(id: "rId1", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout", target: "../slideLayouts/slideLayout1.xml"),
		Relationship(id: "rId2", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout", target: "../slideLayouts/slideLayout2.xml"),
		Relationship(id: "rId3", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme", target: "../theme/theme1.xml")
	])

	private static func slideLayoutXML(style: PresentationStyle, isTitle: Bool) -> String {
		let frames = style.frames(title: isTitle, images: false, text: true, table: false)
		let layoutType = isTitle ? "title" : "obj"
		let name = isTitle ? "Title Slide" : "Title and Content"
		let titlePlaceholder = layoutPlaceholderXML(
			id: 2,
			name: isTitle ? "Title" : "Slide title",
			type: isTitle ? "ctrTitle" : "title",
			index: 0,
			position: frames.heading
		)
		let bodyPlaceholder = layoutPlaceholderXML(
			id: 3,
			name: isTitle ? "Subtitle" : "Content",
			type: isTitle ? "subTitle" : "body",
			index: 1,
			position: frames.body
		)
		return xmlHeader + """
		<p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="\(layoutType)" preserve="1"><p:cSld name="\(name)"><p:spTree>\(groupShapeRoot)\(titlePlaceholder)\(bodyPlaceholder)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>
		"""
	}

	private static func layoutPlaceholderXML(
		id: Int,
		name: String,
		type: String,
		index: Int,
		position: (x: Int, y: Int, width: Int, height: Int)
	) -> String {
		let placeholderIndexXML = index == 0 ? "" : " idx=\"\(index)\""
		return """
		<p:sp><p:nvSpPr><p:cNvPr id="\(id)" name="\(xmlAttribute(name))"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="\(type)"\(placeholderIndexXML)/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="\(position.x)" y="\(position.y)"/><a:ext cx="\(position.width)" cy="\(position.height)"/></a:xfrm></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang="en-US"/></a:p></p:txBody></p:sp>
		"""
	}

	private static let slideLayoutRelationshipsXML = relationshipsXML([
		Relationship(id: "rId1", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster", target: "../slideMasters/slideMaster1.xml")
	])

	private static func notesMasterXML(language: String, style: PresentationStyle) -> String {
		let placeholders = [
			notesMasterPlaceholderXML(id: 2, name: "Header", type: "hdr", index: 0, x: 685_800, y: 440_000, width: 2_700_000, height: 300_000, language: language),
			notesMasterPlaceholderXML(id: 3, name: "Date", type: "dt", index: 1, x: 3_450_000, y: 440_000, width: 2_700_000, height: 300_000, language: language),
			notesMasterPlaceholderXML(id: 4, name: "Slide image", type: "sldImg", index: 2, x: 685_800, y: 1_143_000, width: 5_486_400, height: 3_086_100, language: language),
			notesMasterPlaceholderXML(id: 5, name: "Notes body", type: "body", index: 3, x: 685_800, y: 4_400_550, width: 5_486_400, height: 3_600_450, language: language),
			notesMasterPlaceholderXML(id: 6, name: "Footer", type: "ftr", index: 4, x: 685_800, y: 8_450_000, width: 2_700_000, height: 300_000, language: language),
			notesMasterPlaceholderXML(id: 7, name: "Slide number", type: "sldNum", index: 5, x: 3_450_000, y: 8_450_000, width: 2_700_000, height: 300_000, language: language)
		].joined()
		return xmlHeader + """
		<p:notesMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg><p:spTree>\(groupShapeRoot)\(placeholders)</p:spTree></p:cSld><p:clrMap accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" bg1="lt1" bg2="lt2" folHlink="folHlink" hlink="hlink" tx1="dk1" tx2="dk2"/><p:hf hdr="0" ftr="0" dt="0" sldNum="0"/><p:notesStyle>\(textStyleLevels(fontSize: style[.notes].size * 100, color: "tx1", bulletIndent: true, language: language))</p:notesStyle></p:notesMaster>
		"""
	}

	private static let notesMasterRelationshipsXML = relationshipsXML([
		Relationship(id: "rId1", type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme", target: "../theme/theme1.xml")
	])

	private static var defaultTextStyleXML: String {
		"<p:defaultTextStyle><a:defPPr><a:defRPr lang=\"en-US\"/></a:defPPr>\(textStyleLevels(fontSize: 1800, color: "tx1"))</p:defaultTextStyle>"
	}

	private static func textStyleLevels(
		fontSize: Int,
		color: String,
		bold: Bool = false,
		heading: Bool = false,
		bulletIndent: Bool = false,
		language: String = "en-US"
	) -> String {
		let role = heading ? "+mj" : "+mn"
		return (1...9).map { level in
			let margin = bulletIndent ? 457_200 + (level - 1) * 365_760 : 0
			let indent = bulletIndent ? -228_600 : 0
			let boldAttribute = bold ? " b=\"1\"" : ""
			return "<a:lvl\(level)pPr marL=\"\(margin)\" indent=\"\(indent)\" algn=\"l\" defTabSz=\"914400\" rtl=\"0\" eaLnBrk=\"1\" latinLnBrk=\"0\" hangingPunct=\"1\"><a:defRPr lang=\"\(xmlAttribute(language))\" sz=\"\(fontSize)\" kern=\"1200\"\(boldAttribute)><a:solidFill><a:schemeClr val=\"\(color)\"/></a:solidFill><a:latin typeface=\"\(role)-lt\"/><a:ea typeface=\"\(role)-ea\"/><a:cs typeface=\"\(role)-cs\"/></a:defRPr></a:lvl\(level)pPr>"
		}.joined()
	}

	private static func notesPlaceholderXML(
		id: Int,
		name: String,
		type: String,
		index: Int
	) -> String {
		"<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(xmlAttribute(name))\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"\(type)\" idx=\"\(index)\"/></p:nvPr></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang=\"en-US\"/></a:p></p:txBody></p:sp>"
	}

	private static func notesMasterPlaceholderXML(
		id: Int,
		name: String,
		type: String,
		index: Int,
		x: Int,
		y: Int,
		width: Int,
		height: Int,
		language: String
	) -> String {
		"<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(xmlAttribute(name))\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"\(type)\" idx=\"\(index)\"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"\(x)\" y=\"\(y)\"/><a:ext cx=\"\(width)\" cy=\"\(height)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang=\"\(xmlAttribute(language))\"/></a:p></p:txBody></p:sp>"
	}

	private static func themeXML(_ style: PresentationStyle) -> String {
		let theme = style.theme
		return xmlHeader + """
		<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="ghostWriter \(xmlAttribute(theme.label))"><a:themeElements><a:clrScheme name="ghostWriter \(xmlAttribute(theme.label))"><a:dk1><a:srgbClr val="\(style[color: .body])"/></a:dk1><a:lt1><a:srgbClr val="\(style[color: .background])"/></a:lt1><a:dk2><a:srgbClr val="\(style[color: .secondary])"/></a:dk2><a:lt2><a:srgbClr val="\(style[color: .headerBackground])"/></a:lt2><a:accent1><a:srgbClr val="\(style[color: .accent])"/></a:accent1><a:accent2><a:srgbClr val="\(style[color: .border])"/></a:accent2><a:accent3><a:srgbClr val="\(style[color: .title])"/></a:accent3><a:accent4><a:srgbClr val="\(style[color: .heading])"/></a:accent4><a:accent5><a:srgbClr val="\(style[color: .header])"/></a:accent5><a:accent6><a:srgbClr val="\(style[color: .code])"/></a:accent6><a:hlink><a:srgbClr val="\(style[color: .link])"/></a:hlink><a:folHlink><a:srgbClr val="\(style[color: .link])"/></a:folHlink></a:clrScheme><a:fontScheme name="ghostWriter"><a:majorFont><a:latin typeface="\(xmlAttribute(style[.heading].family))"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont><a:minorFont><a:latin typeface="\(xmlAttribute(style[.body].family))"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme><a:fmtScheme name="ghostWriter"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:prstDash val="solid"/></a:ln><a:ln w="25400"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:prstDash val="solid"/></a:ln><a:ln w="38100"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:prstDash val="solid"/></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>
		"""
	}

	private static func contentTypesXML(
		slideCount: Int,
		noteSlideNumbers: [Int],
		media: [MediaPart]
	) -> String {
		var defaults: [String: String] = [:]
		for part in media {
			defaults[URL(fileURLWithPath: part.fileName).pathExtension.lowercased()] = part.mediaType
		}
		let imageDefaults = defaults.keys.sorted().map { ext in
			"<Default Extension=\"\(xmlAttribute(ext))\" ContentType=\"\(xmlAttribute(defaults[ext] ?? "application/octet-stream"))\"/>"
		}.joined()
		let slides = (1...slideCount).map {
			"<Override PartName=\"/ppt/slides/slide\($0).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>"
		}.joined()
		let notes = noteSlideNumbers.map {
			"<Override PartName=\"/ppt/notesSlides/notesSlide\($0).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.notesSlide+xml\"/>"
		}.joined()
		let notesPackageParts = noteSlideNumbers.isEmpty ? "" : "<Override PartName=\"/ppt/notesMasters/notesMaster1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml\"/>"
		return xmlHeader + """
		<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>\(imageDefaults)<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/><Override PartName="/ppt/presProps.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presProps+xml"/><Override PartName="/ppt/viewProps.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.viewProps+xml"/><Override PartName="/ppt/tableStyles.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.tableStyles+xml"/><Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/><Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/><Override PartName="/ppt/slideLayouts/slideLayout2.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/><Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>\(notesPackageParts)\(slides)\(notes)<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/><Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/></Types>
		"""
	}

	private static let packageRelationshipsXML = xmlHeader + """
	<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/></Relationships>
	"""

	private static func corePropertiesXML(title: String, language: String) -> String {
		xmlHeader + "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>\(xmlText(title))</dc:title><dc:creator>ghostWriter</dc:creator><dc:language>\(xmlText(language))</dc:language><cp:lastModifiedBy>ghostWriter</cp:lastModifiedBy></cp:coreProperties>"
	}

	private static func appPropertiesXML(slideCount: Int, notesCount: Int) -> String {
		xmlHeader + "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\" xmlns:vt=\"http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes\"><Application>ghostWriter</Application><PresentationFormat>Widescreen</PresentationFormat><Slides>\(slideCount)</Slides><Notes>\(notesCount)</Notes></Properties>"
	}

	private static let presentationPropertiesXML = xmlHeader + "<p:presentationPr xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\"/>"
	private static let viewPropertiesXML = xmlHeader + "<p:viewPr xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" lastView=\"sldView\"><p:normalViewPr horzBarState=\"maximized\"><p:restoredLeft sz=\"15987\"/><p:restoredTop sz=\"94660\"/></p:normalViewPr><p:slideViewPr><p:cSldViewPr snapToGrid=\"0\" snapToObjects=\"1\"><p:cViewPr varScale=\"1\"><p:scale><a:sx n=\"100\" d=\"100\"/><a:sy n=\"100\" d=\"100\"/></p:scale><p:origin x=\"0\" y=\"0\"/></p:cViewPr><p:guideLst/></p:cSldViewPr></p:slideViewPr><p:notesTextViewPr><p:cViewPr><p:scale><a:sx n=\"1\" d=\"1\"/><a:sy n=\"1\" d=\"1\"/></p:scale><p:origin x=\"0\" y=\"0\"/></p:cViewPr></p:notesTextViewPr><p:gridSpacing cx=\"76200\" cy=\"76200\"/></p:viewPr>"
	private static let tableStylesXML = xmlHeader + "<a:tblStyleLst xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" def=\"{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}\"/>"

	private static func relationshipsXML(_ relationships: [Relationship]) -> String {
		let body = relationships.map { relationship in
			let mode = relationship.external ? " TargetMode=\"External\"" : ""
			return "<Relationship Id=\"\(relationship.id)\" Type=\"\(relationship.type)\" Target=\"\(xmlAttribute(relationship.target))\"\(mode)/>"
		}.joined()
		return xmlHeader + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\(body)</Relationships>"
	}

	private static let groupShapeRoot = "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>"

	private static func imageRatio(data: Data, mediaType: String) -> Double {
		if mediaType != "image/svg+xml",
			let source = CGImageSourceCreateWithData(data as CFData, nil),
			let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
			let width = properties[kCGImagePropertyPixelWidth] as? Double,
			let height = properties[kCGImagePropertyPixelHeight] as? Double,
			width > 0, height > 0 {
			return width / height
		}
		if let text = String(data: data, encoding: .utf8),
			let match = text.firstMatch(of: /viewBox\s*=\s*["']\s*[-\d.]+\s+[-\d.]+\s+([\d.]+)\s+([\d.]+)\s*["']/),
			let width = Double(match.1), let height = Double(match.2), height > 0 {
			return width / height
		}
		return 4.0 / 3.0
	}

	private static func data(_ string: String) -> Data { Data(string.utf8) }

	private static func xmlText(_ value: String) -> String {
		value.replacingOccurrences(of: "&", with: "&amp;")
			.replacingOccurrences(of: "<", with: "&lt;")
			.replacingOccurrences(of: ">", with: "&gt;")
	}

	private static func xmlAttribute(_ value: String) -> String {
		xmlText(value)
			.replacingOccurrences(of: "\"", with: "&quot;")
			.replacingOccurrences(of: "'", with: "&apos;")
	}
}

nonisolated enum PowerPointExportError: LocalizedError, Equatable, Sendable {
	case couldNotCreateDocument
	case fontUnavailable(String)
	case titleTooLong(String)
	case slideTooFull(String)
	case tooManyImages(String)

	var errorDescription: String? {
		switch self {
		case .fontUnavailable(let family):
			return String(localized: "The font “\(family)” is unavailable on this device. Choose another font family.")
		case .couldNotCreateDocument:
			return String(localized: "Could not create the presentation. Check the document and export again.")
		case .titleTooLong(let title):
			return String(localized: "The title “\(title)” doesn’t fit on the slide. Shorten the title.")
		case .slideTooFull(let title):
			return String(localized: "The slide “\(title)” contains too much content. Add another level 2 heading.")
		case .tooManyImages(let title):
			return String(localized: "The slide “\(title)” contains more than four images. Add another level 2 heading.")
		}
	}
}

extension PowerPointWriter {
	// Preview examples use the same parser, list insets, font metrics, table
	// widths and image frames as exported content. No ZIP or file is created.
	nonisolated static func sample(_ sample: PresentationSample, style: PresentationStyle) -> PresentationPreviewPlan {
		var plan = PresentationPreviewPlan()
		let title = sample == .title
		let frames = style.frames(title: title, images: sample == .image, text: true, table: sample == .table)
		let measurements = FontMeasurements(style: style)
		let document = MarkdownDocumentParser.parse(sample.markdown)
		let content = styledContent(document.blocks, language: "en", style: style, subtitle: title)
		func item(_ paragraph: Paragraph, frame: Frame, color: PresentationColor,
			fill: PresentationColor? = nil, cell: Bool = false) -> PresentationPreviewPlan.Item {
			var type = style[paragraph.role]
			type.size = paragraph.fontSize / 100
			type.bold = paragraph.bold
			type.alignment = SlideAlignment.allCases.first { $0.xml == paragraph.alignment } ?? .left
			let prefix = paragraph.markerIsNone ? "" : "• "
			return .init(frame: frame, text: prefix + paragraph.runs.map(\.text).joined(),
				type: type, color: color, fill: fill, cell: cell)
		}
		do {
			let heading = titleParagraph([.text(sample.heading)], title, style)
			plan.items.append(item(heading, frame: frames.heading, color: title ? .title : .heading))
			if try measuredHeight(heading, width: frames.heading.width, title: sample.heading,
				measurements: measurements) > frames.heading.height {
				plan.issues.append(String(localized: "\(NSLocalizedString(sample.rawValue, comment: "")), the title exceeds its available space."))
			}
			var y = frames.body.y
			for part in content {
				switch part {
				case .text(let values):
					for paragraph in try spacedLists(values, measurements: measurements) {
						let inset = listTextInset(paragraph)
						let height = try measuredHeight(paragraph, width: frames.body.width,
							title: sample.heading, measurements: measurements)
						let offset = paragraph.markerIsNone ? 0 : inset - paragraph.listHangingIndent
						let color: PresentationColor = paragraph.code ? .code : paragraph.color == "accent1" ? .accent :
							paragraph.runs.first?.hyperlink != nil ? .link : title ? .secondary : .body
						plan.items.append(item(paragraph, frame: (frames.body.x + offset, y, frames.body.width - offset, height),
							color: color, fill: paragraph.code ? .codeBackground : nil))
						y += height
					}
				case .table(let table):
					let grid = try layoutTable(table, width: frames.body.width, title: sample.heading, measurements: measurements)
					for (row, cells) in grid.cells.enumerated() {
						var x = frames.body.x
						for (column, cell) in cells.enumerated() {
							let header = grid.hasHeader && row == 0
							plan.items.append(item(cell, frame: (x, y, grid.widths[column], grid.heights[row]),
								color: header ? .header : .body, fill: header ? .headerBackground : .background, cell: true))
							x += grid.widths[column]
						}
						y += grid.heights[row]
					}
				}
			}
			if y > frames.body.y + frames.body.height {
				plan.issues.append(String(localized: "\(NSLocalizedString(sample.rawValue, comment: "")), content extends below the slide margin."))
			}
			if sample == .image {
				plan.picture = style.layout.picture(in: frames.pictures, index: 0, count: 1, ratio: 1)
			}
		} catch PowerPointExportError.slideTooFull {
			plan.issues.append(String(localized: "\(NSLocalizedString(sample.rawValue, comment: "")), content exceeds the available width."))
		} catch {
			plan.issues.append(String(localized: "\(NSLocalizedString(sample.rawValue, comment: "")), \(error.localizedDescription)"))
		}
		return plan
	}
}
