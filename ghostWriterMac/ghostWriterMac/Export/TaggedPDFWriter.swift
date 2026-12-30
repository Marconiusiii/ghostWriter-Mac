// Core Text lays out each page. Core Graphics tags the drawing operations
// so the final PDF can associate visible content with its logical structure.

import CoreGraphics
import CoreText
import ImageIO
import Foundation
import AppKit

nonisolated enum TaggedPDFWriter {

	// MARK: - Page geometry

	// US Letter at 72 points per inch with one-inch margins.
	private static let pageSize = CGSize(width: 612, height: 792)
	private static let margin = CGFloat(72)

	private static var contentWidth: CGFloat { pageSize.width - margin * 2 }
	private static var contentTop: CGFloat { pageSize.height - margin }
	private static var contentBottom: CGFloat { margin }

	// MARK: - Entry point

	static func write(
		title: String,
		document: ExportDocument,
		resources: ProjectExportResources,
		documentLanguage: String,
		includesTableOfContents: Bool,
		startsDocumentsOnNewPages: Bool = true
	) throws -> Data {
		var pages: [String: Int] = [:]
		// The table of contents changes pagination. Re-render until every printed page
		// reference matches its heading destination in that same rendering.
		for _ in 0..<12 {
			try Task.checkCancellation()
			let result = try render(title: title, document: document, resources: resources,
									documentLanguage: documentLanguage, startsDocumentsOnNewPages: startsDocumentsOnNewPages,
									contentsPages: includesTableOfContents ? pages : nil)
			if let data = result.data { return data }
			pages = result.pages
		}
		throw PDFExportError.contentsPaginationFailed
	}

	private static func render(title: String, document: ExportDocument, resources: ProjectExportResources,
								documentLanguage: String, startsDocumentsOnNewPages: Bool,
								contentsPages: [String: Int]?) throws -> (data: Data?, pages: [String: Int]) {
		// Only XML 1.0 characters can be shared by the Info and XMP titles.
		let titleScalars = title.unicodeScalars.filter { scalar in
			switch scalar.value {
			case 9, 10, 13, 0x20...0xD7FF, 0xE000...0xFFFD, 0x10000...0x10FFFF: true
			default: false
			}
		}
		let trimmedTitle = String(titleScalars).trimmingCharacters(in: .whitespacesAndNewlines)
		let documentTitle = trimmedTitle.isEmpty ? "Document" : trimmedTitle

		let data = NSMutableData()
		guard let consumer = CGDataConsumer(data: data) else {
			throw PDFExportError.couldNotCreateDocument
		}

		// A PDF without a title falls back to its file name in assistive
		// technology, and a document-properties title is also what a reader
		// announces when the file opens — so it is set even when the body
		// supplies its own heading.
		var mediaBox = CGRect(origin: .zero, size: pageSize)
		let auxiliary: [CFString: Any] = [
			kCGPDFContextTitle: documentTitle,
			kCGPDFContextCreator: "ghostWriter"
		]

		guard let context = CGContext(
			consumer: consumer,
			mediaBox: &mediaBox,
			auxiliary as CFDictionary
		) else {
			throw PDFExportError.couldNotCreateDocument
		}

		let xmlTitle = documentTitle.replacingOccurrences(of: "&", with: "&amp;")
			.replacingOccurrences(of: "<", with: "&lt;")
			.replacingOccurrences(of: ">", with: "&gt;")
		let metadata = """
		<x:xmpmeta xmlns:x="adobe:ns:meta/">
			<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
				<rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/">
					<dc:title><rdf:Alt><rdf:li xml:lang="x-default">\(xmlTitle)</rdf:li></rdf:Alt></dc:title>
				</rdf:Description>
			</rdf:RDF>
		</x:xmpmeta>
		"""
		context.addDocumentMetadata(Data(metadata.utf8) as CFData)

		var state = RenderState(
			context: context,
			resources: resources
		)

		context.beginPDFPage(pageAttributes())
		state.pageIsOpen = true
		state.cursor = contentTop

		// Everything hangs off one Document element spanning every page, which
		// is what makes the file a single continuous reading order rather than
		// a sequence of unrelated pages.
		//
		// The language is not set here. CGPDFContext accepts a languageText
		// property and then discards it, so it is written into the catalog
		// when the structure tree is finalized.
		let opening = contentsPages == nil ? 0 : ExportTableOfContents.openingTitleBlockCount(document.blocks)
		let headings = contentsPages == nil ? [] : Array(document.headings().dropFirst(opening > 0 ? 1 : 0))
		func firstChapter(_ blocks: ArraySlice<ExportBlock>, state: inout RenderState) {
			draw(Array(blocks.prefix(opening)), state: &state)
			if let contentsPages, !headings.isEmpty {
				drawHeading(level: 2, content: [.text(String(localized: "Table of Contents"))], state: &state, registersDestination: false)
				draw([ExportTableOfContents.list(headings, pages: contentsPages)], state: &state)
				if blocks.count > opening { newPage(&state) }
			}
			draw(Array(blocks.dropFirst(opening)), state: &state)
		}
		tagged(.document, state: &state) { state in
			if document.blocks.isEmpty && document.compilationSections.isEmpty {
				// Quartz otherwise attaches an empty marked-content sequence to Document.
				tagged(.paragraph, state: &state) { _ in }
				return
			}
			if document.compilationSections.isEmpty {
				firstChapter(document.blocks[...], state: &state)
			}
			for (index, section) in document.compilationSections.enumerated() {
				if Task.isCancelled { break }
				if index > 0 {
					if startsDocumentsOnNewPages { newPage(&state) }
					else { state.cursor -= 12 }
				}
				state.pendingChapter = "document-\(index + 1)"
				tagged(.section, state: &state) { state in
					let blocks = document.blocks[section.start..<section.end]
					if index == 0 { firstChapter(blocks, state: &state) }
					else { draw(Array(blocks), state: &state) }
				}
			}
		}

		if state.pageIsOpen {
			context.endPDFPage()
		}
		context.closePDF()

		try Task.checkCancellation()
		guard data.length > 0 else {
			throw PDFExportError.couldNotCreateDocument
		}

		// Only finalize the structure tree for the pass that will be saved.
		if let contentsPages, contentsPages != state.headingPages {
			return (nil, state.headingPages)
		}
		let completedStructure = try PDFStructureFinalizer.finalizing(
			data as Data, language: documentLanguage,
			figureAlternativeTexts: state.figureAlternativeTexts,
			actualTexts: state.actualTexts,
			pageLinks: state.pageLinks,
			headingDestinations: state.headingDestinations,
			orderedLists: state.orderedLists,
			noteIDs: state.noteIDs,
			continuedDepths: state.continuedDepths,
			sectionLanguages: document.compilationSections.map(\.language)
		)

		return (completedStructure, state.headingPages)
	}

	private static func pageAttributes() -> CFDictionary {
		// The media box is repeated per page; beginPDFPage takes it even though
		// the context already carries a default.
		let box = CGRect(origin: .zero, size: pageSize)
		return [
			kCGPDFContextMediaBox: NSValue(rect: box)
		] as CFDictionary
	}

	// MARK: - Render state

	/// Tracks where on the page the next block goes, and how deep the tag tree
	/// currently is.
	private struct RenderState {
		struct ActiveTag {
			let type: CGPDFTagType
			let properties: [CGPDFTagProperty: String]
			let noteID: String?
		}

		let context: CGContext
		let resources: ProjectExportResources
		let imageBudget = ExportImageResource.Budget()
		var cursor: CGFloat = 0
		var pageIsOpen = false
		/// Left edge of the current text column. Lists and quotes shift it.
		var leftInset: CGFloat = 0
		var activeTags: [ActiveTag] = []
		var continuedDepths: [Int] = []
		var figureAlternativeTexts: [String] = []
		var actualTexts: [String] = []
		var pageLinks: [Int: [PDFStructureFinalizer.LinkAnnotation]] = [:]
		var noteIDs: [String] = []
		var headingDestinations: [[String]] = []
		var pendingChapter: String?
		var orderedLists: [Bool] = []
		var headingCounter = 0
		var pageNumber = 1
		var headingPages: [String: Int] = [:]

		var availableWidth: CGFloat {
			contentWidth - leftInset
		}

		var originX: CGFloat {
			margin + leftInset
		}

		var remainingHeight: CGFloat {
			cursor - contentBottom
		}
	}

	/// Ends the current page and starts a new one.
	///
	/// PDF structure elements cannot remain open while a page is ended. Close
	/// the active hierarchy before the break and reopen the same hierarchy on
	/// the new page so every page has a valid marked-content relationship.
	private static func newPage(_ state: inout RenderState, continuesInline: Bool = false) {
		state.continuedDepths.append(state.activeTags.count + (continuesInline ? 1 : 0))
		state.pageNumber += 1
		if state.pageIsOpen {
			for _ in state.activeTags.reversed() {
				CGPDFContextEndTag(state.context)
			}
			state.context.endPDFPage()
		}
		state.context.beginPDFPage(pageAttributes())
		for tag in state.activeTags {
			if let id = tag.noteID { state.noteIDs.append(id) }
			CGPDFContextBeginTag(
				state.context,
				tag.type,
				tag.properties as CFDictionary
			)
		}
		state.pageIsOpen = true
		state.cursor = contentTop
	}

	private static func ensureSpace(_ needed: CGFloat, state: inout RenderState) {
		if state.remainingHeight < needed {
			newPage(&state)
		}
	}

	// MARK: - Tagging

	/// Opens a structure element, runs `body`, and closes it.
	///
	/// Every drawing operation must sit inside a tag. Anything drawn outside
	/// one becomes untagged content, which conforming readers either skip or
	/// announce with no context — either way the reader loses it.
	private static func tagged(
		_ tag: CGPDFTagType,
		properties: [CGPDFTagProperty: String] = [:],
		noteID: String? = nil,
		state: inout RenderState,
		body: (inout RenderState) -> Void
	) {
		// The C function takes a nullable dictionary, but Swift imports the
		// parameter as non-optional, so an empty dictionary stands in for "no
		// properties" — it produces the same tag with no extra attributes.
		if let id = noteID { state.noteIDs.append(id) }
		CGPDFContextBeginTag(state.context, tag, properties as CFDictionary)
		state.activeTags.append(RenderState.ActiveTag(type: tag, properties: properties, noteID: noteID))
		body(&state)
		state.activeTags.removeLast()
		CGPDFContextEndTag(state.context)
	}

	/// The finalizer converts these marks into PDF artifacts.
	private static let decorationTag = CGPDFTagType.nonStructure

	// MARK: - Block dispatch

	private static func draw(_ blocks: [ExportBlock], state: inout RenderState) {
		let ordered = FootnoteMark.listBlocks(blocks)
		for (index, block) in ordered.enumerated() {
			if Task.isCancelled { return }
			switch block {
			case .html(_, let fallback): draw(fallback, state: &state)
			case .heading(let level, let content):
				var following: ExportList?
				if index + 1 < ordered.count, case .list(let list) = ordered[index + 1],
					let first = list.items.first, FootnoteMark.definition(in: first.content) == nil {
					following = list
				}
				drawHeading(level: level, content: content, state: &state, following: following)

			case .paragraph(let content):
				// A paragraph holding nothing but images is the markdown idiom
				// for a figure, so it becomes real Figure elements rather than
				// a paragraph of placeholder text.
				let images = standaloneImages(in: content)
				if !images.isEmpty {
					for image in images {
						drawFigure(image, state: &state)
					}
					continue
				}
				guard !content.isEffectivelyEmpty || FootnoteMark.hasReturnLink(content) else { continue }
				drawParagraph(content, tag: .paragraph, state: &state)

			case .list(let list):
				if let first = list.items.first, FootnoteMark.definition(in: first.content) != nil {
					for item in list.items {
						guard let note = FootnoteMark.definition(in: item.content) else { continue }
						tagged(.note, noteID: note.targetID, state: &state) { state in
							drawParagraph(item.content, tag: .paragraph, state: &state)
							draw(item.children, state: &state)
						}
					}
				} else {
					drawList(list, state: &state)
				}

			case .table(let table):
				drawTable(table, state: &state)

			case .blockQuote(let children):
				drawBlockQuote(children, state: &state)

			case .codeBlock(let language, let code):
				drawCodeBlock(language: language, code: code, state: &state)

			case .thematicBreak:
				drawThematicBreak(state: &state)
			}
		}
	}

	// MARK: - Figures

	private static func inlineText(_ content: [ExportInline], style: PDFTextLayout.InlineStyle,
									width: CGFloat, resources: ProjectExportResources, budget: ExportImageResource.Budget) -> NSAttributedString {
		var style = style
		style.resolveImage = { image in
			guard let loaded = loadImage(image, resources: resources, budget: budget) else { return nil }
			return PDFTextLayout.InlineFigure(image: loaded, width: width, height: contentTop - contentBottom - 16,
												alt: image.isDecorative ? nil : image.alternativeText)
		}
		return PDFTextLayout.attributedString(for: content, style: style)
	}

	/// Returns the images in a paragraph that consists only of images and
	/// whitespace. A paragraph mixing images with prose is left alone, because
	/// there the image belongs inside the sentence.
	private static func standaloneImages(in content: [ExportInline]) -> [ExportImage] {
		var images: [ExportImage] = []

		for span in content {
			switch span {
			case .image(let image):
				images.append(image)
			case .text(let value):
				guard value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
					return []
				}
			case .lineBreak:
				continue
			default:
				return []
			}
		}

		return images
	}

	/// Draws an image as a Figure element carrying its alternative text.
	///
	/// The alt text is what a screen reader announces in place of the picture,
	/// so it is attached as a tag property rather than drawn on the page. An
	/// image with empty alt text is decorative by markdown convention: it is
	/// drawn, but tagged as decoration so it is passed over silently instead of
	/// being announced as an unlabelled graphic.
	private static func drawFigure(_ image: ExportImage, state: inout RenderState) {
		let metrics = PDFTextLayout.metrics

		guard let loaded = loadImage(image, resources: state.resources, budget: state.imageBudget) else {
			// An image that cannot be found still has to be accounted for —
			// silently dropping it would leave the reader unaware that the
			// document referred to a picture at all.
			guard let alt = image.alternativeText, !alt.isEmpty else { return }
			var style = PDFTextLayout.InlineStyle(size: metrics.body)
			style.italic = true
			style.color = PDFPalette.secondary
			drawParagraph(
				[.text("[Image not available: \(alt)]")],
				tag: .paragraph,
				state: &state,
				style: style
			)
			return
		}

		// Scale to fit the column, never up — enlarging a small image past its
		// natural size only makes it blurrier.
		let pixelWidth = CGFloat(loaded.width)
		let pixelHeight = CGFloat(loaded.height)
		guard pixelWidth > 0, pixelHeight > 0 else { return }

		let scale = min(1, state.availableWidth / pixelWidth)
		var drawWidth = pixelWidth * scale
		var drawHeight = pixelHeight * scale

		// An image taller than the text column would never fit on any page, so
		// it is bounded by the page height as well.
		let maximumHeight = contentTop - contentBottom
		if drawHeight > maximumHeight {
			let shrink = maximumHeight / drawHeight
			drawWidth *= shrink
			drawHeight *= shrink
		}

		state.cursor -= metrics.paragraphSpacing / 2
		ensureSpace(drawHeight, state: &state)

		let properties: [CGPDFTagProperty: String] = image.isDecorative
			? [:]
			: [.alternativeText: image.alternativeText ?? ""]
		if !image.isDecorative {
			state.figureAlternativeTexts.append(image.alternativeText ?? "")
		}

		tagged(
			image.isDecorative ? decorationTag : .figure,
			properties: properties,
			state: &state
		) { state in
			let rect = CGRect(
				x: state.originX,
				y: state.cursor - drawHeight,
				width: drawWidth,
				height: drawHeight
			)
			state.context.draw(loaded, in: rect)
		}

		state.cursor -= drawHeight + metrics.paragraphSpacing
	}

	// Each pagination pass has its own budget. Missing references accumulate
	// in the export's shared review so the user sees each path just once.
	private static func loadImage(
		_ image: ExportImage, resources: ProjectExportResources, budget: ExportImageResource.Budget
	) -> CGImage? {
		guard let file = resources.embeddedImage(image.source, budget: budget),
			ExportImageResource.isValidDocumentImage(file.data, extension: (file.fileName as NSString).pathExtension),
			let source = CGImageSourceCreateWithData(file.data as CFData, nil),
			let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil),
			let normalized = normalizedImageForPDF(decoded) else {
			resources.unavailableImage(image.source)
			return nil
		}
		return normalized
	}

	/// Quartz PDF output can produce an invalid image colour-space dictionary
	/// for otherwise decodable indexed or grayscale-plus-alpha images. Drawing
	/// through a standard sRGB bitmap first gives every embedded image a stable
	/// eight-bit RGB representation that PDF readers agree on.
	private static func normalizedImageForPDF(_ image: CGImage) -> CGImage? {
		guard image.width > 0, image.height > 0,
				let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
				let context = CGContext(
				data: nil,
				width: image.width,
				height: image.height,
				bitsPerComponent: 8,
				bytesPerRow: image.width * 4,
				space: colorSpace,
				bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
				) else { return nil }
		context.interpolationQuality = .high
		context.draw(
			image,
			in: CGRect(x: 0, y: 0, width: image.width, height: image.height)
		)
		return context.makeImage()
	}

	// MARK: - Headings

	private static func drawHeading(
		level: Int,
		content: [ExportInline],
		state: inout RenderState,
		registersDestination: Bool = true,
		following: ExportList? = nil
	) {
		guard !content.isEffectivelyEmpty else { return }

		let metrics = PDFTextLayout.metrics
		let style = PDFTextLayout.InlineStyle(
			size: metrics.headingSize(level: level),
			bold: true
		)
		let attributed = inlineText(content, style: style, width: state.availableWidth, resources: state.resources, budget: state.imageBudget)
		let lines = PDFTextLayout.lines(for: attributed, width: state.availableWidth)

		state.cursor -= metrics.headingSpacingBefore(level: level)

		// Keep a heading with at least the first line of what follows. A
		// heading stranded at the foot of a page reads as though its section
		// were empty.
		let height = PDFTextLayout.height(of: lines)
		var needed = height + metrics.body * 2
		if let following {
			let heading = height + metrics.paragraphSpacing / 2
			let room = pageHeight - heading
			let plan = listSpace(following, width: state.availableWidth, resources: state.resources)
			if plan.full <= room {
				needed = heading + plan.full
			} else if plan.full > pageHeight {
				needed = heading + (plan.first <= room ? plan.first : plan.line)
			}
		}
		ensureSpace(needed, state: &state)

		var destinations: [String] = []
		if registersDestination {
			state.headingCounter += 1
			let identifier = "heading-\(state.headingCounter)"
			destinations.append(identifier)
			state.headingPages[identifier] = state.pageNumber
			state.context.addDestination(identifier as CFString, at: CGPoint(x: state.originX, y: state.cursor))
			if let chapter = state.pendingChapter {
				destinations.append(chapter)
				state.context.addDestination(chapter as CFString, at: CGPoint(x: state.originX, y: state.cursor))
				state.pendingChapter = nil
			}
		}
		state.headingDestinations.append(destinations)
		tagged(headingTag(level: level), state: &state) { state in
			drawLines(lines, attributed: attributed, state: &state)
		}

		state.cursor -= metrics.paragraphSpacing / 2
	}

	/// Maps a markdown heading level to its PDF tag. Levels beyond six are
	/// clamped, because the format defines no deeper heading and an unknown tag
	/// would strip the semantics entirely.
	private static func headingTag(level: Int) -> CGPDFTagType {
		switch level {
		case 1: return .header1
		case 2: return .header2
		case 3: return .header3
		case 4: return .header4
		case 5: return .header5
		default: return .header6
		}
	}

	// MARK: - Paragraphs

	private static func drawParagraph(
		_ content: [ExportInline],
		tag: CGPDFTagType,
		state: inout RenderState,
		style overrideStyle: PDFTextLayout.InlineStyle? = nil,
		spacingAfter: CGFloat? = nil
	) {
		let metrics = PDFTextLayout.metrics
		let style = overrideStyle ?? PDFTextLayout.InlineStyle(size: metrics.body)
		let attributed = inlineText(content, style: style, width: state.availableWidth, resources: state.resources, budget: state.imageBudget)
		let lines = PDFTextLayout.lines(for: attributed, width: state.availableWidth)
		guard !lines.isEmpty else { return }

		tagged(tag, state: &state) { state in
			drawLines(lines, attributed: attributed, state: &state)
		}

		state.cursor -= spacingAfter ?? metrics.paragraphSpacing
	}

	private struct PositionedLine {
		let line: PDFTextLayout.Line
		let x: CGFloat
		let baseline: CGFloat
	}

	private static func drawLines(
		_ lines: [PDFTextLayout.Line],
		attributed: NSAttributedString,
		state: inout RenderState,
		alignment: ExportAlignment = .natural,
		width: CGFloat? = nil
	) {
		var page: [PositionedLine] = []
		for line in lines {
			if state.remainingHeight < line.height {
				drawPageText(page, attributed: attributed, state: &state)
				let index = line.range.location
				let continues = !page.isEmpty && index > 0 &&
					attributed.attribute(PDFTextLayout.linkStart, at: index - 1, effectiveRange: nil) as? Int ==
					attributed.attribute(PDFTextLayout.linkStart, at: index, effectiveRange: nil) as? Int
				page.removeAll(keepingCapacity: true)
				newPage(&state, continuesInline: continues)
			}
			state.cursor -= line.ascent
			let x = state.originX + PDFTextLayout.offset(for: line, in: width ?? state.availableWidth, alignment: alignment)
			page.append(PositionedLine(line: line, x: x, baseline: state.cursor))
			state.cursor -= line.descent + line.leading
		}
		drawPageText(page, attributed: attributed, state: &state)
	}

	/// A line is a unit of drawing. A text passage or a Markdown link is a unit of reading.
	private static func drawPageText(_ lines: [PositionedLine], attributed: NSAttributedString, state: inout RenderState) {
		guard let first = lines.first, let last = lines.last else { return }
		let pageRange = NSUnionRange(first.line.range, last.line.range)
		var lineIndex = 0
		attributed.enumerateAttribute(PDFTextLayout.linkStart, in: pageRange) { _, range, _ in
			let destination = linkURL(from: attributed.attribute(.link, at: range.location, effectiveRange: nil))
			let text = attributed.attributedSubstring(from: range).string
			let image = attributed.attribute(PDFTextLayout.figure, at: range.location, effectiveRange: nil) as? PDFTextLayout.InlineFigure
			let label = attributed.attribute(PDFTextLayout.definitionLabel, at: range.location, effectiveRange: nil) != nil
			let sourceID = attributed.attribute(PDFTextLayout.anchor, at: range.location, effectiveRange: nil) as? String
			let reference = destination != nil && sourceID != nil
			let tag: CGPDFTagType
			if destination != nil { tag = .link }
			else if let image {
				tag = image.alt == nil ? decorationTag : .figure
				if let alt = image.alt { state.figureAlternativeTexts.append(alt) }
			} else if label { tag = .label }
			else { tag = .span; state.actualTexts.append(text) }
			var rectangles: [CGRect] = []
			func paint(_ state: inout RenderState) {
				tagged(tag, state: &state) { state in
					while lineIndex < lines.count {
						let placed = lines[lineIndex]
						let line = placed.line
						let part = NSIntersectionRange(range, line.range)
						guard part.length > 0 else { break }
						if let image {
							let x = CTLineGetOffsetForStringIndex(line.ctLine, part.location, nil)
							state.context.draw(image.image, in: CGRect(origin: CGPoint(x: placed.x + x, y: placed.baseline), size: image.size))
						} else if part == line.range {
							state.context.textPosition = CGPoint(x: placed.x, y: placed.baseline)
							CTLineDraw(line.ctLine, state.context)
						} else {
							drawLineFragment(part, line: line, attributed: attributed, originX: placed.x,
												baseline: placed.baseline, context: state.context)
						}
						attributed.enumerateAttribute(PDFTextLayout.anchor, in: part) { value, anchorRange, _ in
							guard let id = value as? String else { return }
							let offset = CTLineGetOffsetForStringIndex(line.ctLine, anchorRange.location, nil)
							state.context.addDestination(id as CFString, at: CGPoint(x: placed.x + offset, y: placed.baseline + line.ascent))
						}
						if destination != nil {
							let start = CTLineGetOffsetForStringIndex(line.ctLine, part.location, nil)
							let end = CTLineGetOffsetForStringIndex(line.ctLine, part.upperBound, nil)
							rectangles.append(CGRect(x: placed.x + min(start, end), y: placed.baseline - line.descent,
														width: abs(end - start), height: line.ascent + line.descent))
						}
						if part.upperBound < line.range.upperBound { break }
						lineIndex += 1
					}
				}
			}
			if reference { tagged(.reference, state: &state, body: paint) }
			else { paint(&state) }
			guard let destination, let firstRect = rectangles.first else { return }
			let bounds = rectangles.dropFirst().reduce(firstRect) { $0.union($1) }
			let name = attributed.attribute(PDFTextLayout.linkName, at: range.location, effectiveRange: nil) as? String ?? image?.alt ?? text
			state.pageLinks[state.pageNumber, default: []].append(.init(name: name, rectangles: rectangles, sourceID: sourceID, targetID: destination.fragment))
			if destination.relativeString.hasPrefix("#") {
				state.context.setDestination(String(destination.relativeString.dropFirst()) as CFString, for: bounds)
			} else {
				state.context.setURL(destination as CFURL, for: bounds)
			}
		}
	}

	private static func drawLineFragment(
		_ range: NSRange,
		line: PDFTextLayout.Line,
		attributed: NSAttributedString,
		originX: CGFloat,
		baseline: CGFloat,
		context: CGContext
	) {
		guard range.length > 0 else { return }
		let fragment = attributed.attributedSubstring(from: range)
		let fragmentLine = CTLineCreateWithAttributedString(fragment)
		let offset = CTLineGetOffsetForStringIndex(line.ctLine, range.location, nil)
		context.textPosition = CGPoint(x: originX + offset, y: baseline)
		CTLineDraw(fragmentLine, context)
	}

	private static func linkURL(from value: Any?) -> URL? {
		if let url = value as? URL { return url }
		if let string = value as? String { return URL(string: string) }
		return nil
	}

	// MARK: - Lists

	private static let markerWidth: CGFloat = 22
	private static var pageHeight: CGFloat { contentTop - contentBottom }

	private struct ListSpace {
		let line: CGFloat
		let first: CGFloat
		let full: CGFloat
	}

	private static func itemText(_ item: ExportListItem, width: CGFloat, resources: ProjectExportResources,
		budget: ExportImageResource.Budget) -> NSAttributedString {
		var content = item.content
		if let task = item.taskState {
			content.insert(.text(task.spokenPrefix + " "), at: 0)
		}
		return inlineText(content, style: .init(size: PDFTextLayout.metrics.body),
			width: width, resources: resources, budget: budget)
	}

	// Stop at a pageful. Measurement must not consume the export's image allowance.
	private static func listSpace(_ list: ExportList, width: CGFloat, resources: ProjectExportResources,
		budget: ExportImageResource.Budget = .init()) -> ListSpace {
		let metrics = PDFTextLayout.metrics
		let bodyWidth = width - markerWidth
		var firstLine: CGFloat = 0
		var firstItem: CGFloat = 0
		var height: CGFloat = 0
		for (index, item) in list.items.enumerated() {
			if Task.isCancelled { break }
			let text = itemText(item, width: bodyWidth, resources: resources, budget: budget)
			let lines = PDFTextLayout.lines(for: text, width: bodyWidth)
			let line = lines.first?.height ?? metrics.body * 1.4
			let own = max(line, PDFTextLayout.height(of: lines))
			let total = itemHeight(own, children: item.children, width: bodyWidth, resources: resources, budget: budget)
			if index == 0 {
				firstLine = line
				firstItem = total <= pageHeight ? total : own
			}
			if index > 0 { height += metrics.lineSpacing }
			height += total
			if height > pageHeight { break }
		}
		return ListSpace(line: firstLine, first: firstItem, full: height)
	}

	private static func itemHeight(_ own: CGFloat, children: [ExportBlock], width: CGFloat,
		resources: ProjectExportResources, budget: ExportImageResource.Budget) -> CGFloat {
		let metrics = PDFTextLayout.metrics
		var height = own
		var gap = metrics.lineSpacing
		for child in children {
			if height > pageHeight { break }
			switch child {
			case .list(let nested):
				height += gap + listSpace(nested, width: width, resources: resources, budget: budget).full
				gap = metrics.lineSpacing + metrics.paragraphSpacing / 2
			case .paragraph(let content) where standaloneImages(in: content).isEmpty:
				let text = inlineText(content, style: .init(size: metrics.body), width: width, resources: resources, budget: budget)
				height += gap + PDFTextLayout.height(of: PDFTextLayout.lines(for: text, width: width))
				gap = metrics.paragraphSpacing
			default:
				// Other block types have their own page-break rules.
				return .infinity
			}
		}
		return height
	}

	private static func drawList(_ list: ExportList, state: inout RenderState) {
		let metrics = PDFTextLayout.metrics
		if state.cursor < contentTop {
			let plan = listSpace(list, width: state.availableWidth, resources: state.resources)
			let start = plan.first <= pageHeight ? plan.first : plan.line
			ensureSpace(plan.full <= pageHeight ? plan.full : start, state: &state)
		}
		var number = list.start

		state.orderedLists.append(list.isOrdered)
		tagged(.list, state: &state) { state in
			for item in list.items {
				let marker = list.isOrdered ? "\(number)." : "•"
				number += 1

				drawListItem(item, marker: marker, state: &state)
			}
		}

		state.cursor -= metrics.paragraphSpacing / 2
	}

	private static func drawListItem(
		_ item: ExportListItem,
		marker: String,
		state: inout RenderState
	) {
		let metrics = PDFTextLayout.metrics
		let width = state.availableWidth - markerWidth
		let attributed = itemText(item, width: width, resources: state.resources, budget: state.imageBudget)
		let textInset = state.leftInset + markerWidth
		let lines = PDFTextLayout.lines(for: attributed, width: width)
		let line = lines.first?.height ?? metrics.body * 1.4
		let own = max(line, PDFTextLayout.height(of: lines))
		let total = item.children.isEmpty ? own : itemHeight(own, children: item.children,
			width: width, resources: state.resources, budget: .init())
		ensureSpace(total <= pageHeight ? total : (own <= pageHeight ? own : line), state: &state)

		// Start the item after any page break so its first child is the label.
		tagged(.listItem, state: &state) { state in
			// The marker is tagged as a label, which keeps it out of the item's
			// text but still in the reading order — a reader that announces list
			// position uses it, and one that does not simply skips it.
			let markerBaseline = state.cursor - (lines.first?.ascent ?? metrics.body)
			tagged(.label, state: &state) { state in
				let markerString = NSAttributedString(
					string: marker,
					attributes: [
						.font: NSFont.systemFont(ofSize: metrics.body),
						.foregroundColor: PDFPalette.text
					]
				)
				let markerLine = CTLineCreateWithAttributedString(markerString)
				state.context.textPosition = CGPoint(
					x: margin + state.leftInset,
					y: markerBaseline
				)
				CTLineDraw(markerLine, state.context)
			}

			let outerInset = state.leftInset
			state.leftInset = textInset

			tagged(.listBody, state: &state) { state in
				drawLines(lines, attributed: attributed, state: &state)
				state.cursor -= metrics.lineSpacing
				draw(item.children, state: &state)
			}

			state.leftInset = outerInset
		}
	}

	// MARK: - Block quotes

	private static func drawBlockQuote(_ children: [ExportBlock], state: inout RenderState) {
		let metrics = PDFTextLayout.metrics
		let indent = CGFloat(18)

		state.cursor -= metrics.paragraphSpacing / 2

		let outerInset = state.leftInset
		let startCursor = state.cursor

		state.leftInset = outerInset + indent

		tagged(.blockQuote, state: &state) { state in
			draw(children, state: &state)
		}

		// The vertical rule is drawn after the text, once the quote's extent on
		// this page is known. It is decoration, so it sits inside an artifact
		// tag and is never announced.
		tagged(decorationTag, state: &state) { state in
			let top = min(startCursor, contentTop)
			let bottom = max(state.cursor, contentBottom)
			if top > bottom {
				state.context.setStrokeColor(PDFPalette.quoteBar.cgColor)
				state.context.setLineWidth(2)
				state.context.move(to: CGPoint(x: margin + outerInset + 4, y: top))
				state.context.addLine(to: CGPoint(x: margin + outerInset + 4, y: bottom))
				state.context.strokePath()
			}
		}

		state.leftInset = outerInset
	}

	// MARK: - Code blocks

	private static func drawCodeBlock(
		language: String?,
		code: String,
		state: inout RenderState
	) {
		let metrics = PDFTextLayout.metrics
		let padding = CGFloat(8)

		var style = PDFTextLayout.InlineStyle(size: metrics.code)
		style.monospaced = true
		style.color = PDFPalette.secondary

		// Code is laid out one source line at a time. Long source lines wrap
		// visually instead of being clipped; the underlying text remains one
		// continuous source line because no newline is inserted into it.
		let sourceLines = code.components(separatedBy: "\n")

		state.cursor -= metrics.paragraphSpacing / 2
		ensureSpace(metrics.code * 3, state: &state)

		// A language, when given, is announced before the code so a listener
		// knows what they are about to hear read out character by character.
		if let language, !language.isEmpty {
			var labelStyle = PDFTextLayout.InlineStyle(size: metrics.code)
			labelStyle.italic = true
			labelStyle.color = PDFPalette.secondary
			drawParagraph(
				[.text("Code, \(language):")],
				tag: .paragraph,
				state: &state,
				style: labelStyle,
				spacingAfter: metrics.lineSpacing
			)
		}

		tagged(.code, state: &state) { state in
			for source in sourceLines {
				let attributed = NSAttributedString(
					string: source.isEmpty ? " " : source,
					attributes: [
						.font: NSFont.monospacedSystemFont(ofSize: metrics.code, weight: .regular),
						.foregroundColor: PDFPalette.secondary
					]
				)
				let lines = PDFTextLayout.lines(
					for: attributed,
					width: max(state.availableWidth - padding * 2, 40)
				)
				guard !lines.isEmpty else { continue }

				state.leftInset += padding
				drawLines(
					lines,
					attributed: attributed,
					state: &state
				)
				state.leftInset -= padding
			}
		}

		state.cursor -= metrics.paragraphSpacing
	}

	// MARK: - Thematic break

	private static func drawThematicBreak(state: inout RenderState) {
		let metrics = PDFTextLayout.metrics
		state.cursor -= metrics.paragraphSpacing
		ensureSpace(metrics.paragraphSpacing * 2, state: &state)

		// A horizontal rule is purely visual, so it is an artifact. Announcing
		// "line" at every section break would be noise.
		tagged(decorationTag, state: &state) { state in
			state.context.setStrokeColor(PDFPalette.rule.cgColor)
			state.context.setLineWidth(0.5)
			state.context.move(to: CGPoint(x: margin, y: state.cursor))
			state.context.addLine(to: CGPoint(x: pageSize.width - margin, y: state.cursor))
			state.context.strokePath()
		}

		state.cursor -= metrics.paragraphSpacing
	}

	// MARK: - Tables

	private static func drawTable(_ table: ExportTable, state: inout RenderState) {
		let metrics = PDFTextLayout.metrics
		let columnCount = table.columnCount
		guard columnCount > 0 else { return }

		let widths = columnWidths(for: table, totalWidth: state.availableWidth)
		let cellPadding = CGFloat(5)

		state.cursor -= metrics.paragraphSpacing / 2

		tagged(.table, state: &state) { state in
			// Header rows are grouped in a TableHeader element and body rows in
			// a TableBody. The grouping is what tells a reader which row holds
			// the column labels, so a data cell can be announced with its
			// header rather than as a bare value.
			if !table.headers.isEmpty, !table.headers.allSatisfy(\.isEffectivelyEmpty) {
				tagged(.tableHeader, state: &state) { state in
					drawTableRow(
						cells: table.headers,
						table: table,
						widths: widths,
						padding: cellPadding,
						isHeader: true,
						state: &state
					)
				}
			}

			if !table.rows.isEmpty {
				tagged(.tableBody, state: &state) { state in
					for row in table.rows {
						drawTableRow(
							cells: row,
							table: table,
							widths: widths,
							padding: cellPadding,
							isHeader: false,
							state: &state
						)
					}
				}
			}
		}

		state.cursor -= metrics.paragraphSpacing
	}

	private static func drawTableRow(
		cells: [[ExportInline]],
		table: ExportTable,
		widths: [CGFloat],
		padding: CGFloat,
		isHeader: Bool,
		state: inout RenderState
	) {
		let metrics = PDFTextLayout.metrics
		let columnCount = widths.count

		var style = PDFTextLayout.InlineStyle(size: metrics.body)
		style.bold = isHeader

		var laidOut: [(attributed: NSAttributedString, lines: [PDFTextLayout.Line])] = []
		for column in 0..<columnCount {
			let content = column < cells.count ? cells[column] : []
			let attributed = inlineText(content, style: style, width: max(widths[column] - 2 * padding, 1), resources: state.resources, budget: state.imageBudget)
			let lines = PDFTextLayout.lines(
				for: attributed,
				width: max(widths[column] - padding * 2, 20)
			)
			laidOut.append((attributed, lines))
		}

		let rowHeight = laidOut.map { PDFTextLayout.height(of: $0.lines) }.max() ?? metrics.body
		let totalHeight = rowHeight + padding * 2

		if totalHeight > contentTop - contentBottom {
			// Each column keeps its own line width. When a cell crosses a page,
			// the open row and cell tags continue with it in reading order.
			let inset = state.leftInset
			var bottom = state.cursor
			var start = state.cursor
			tagged(.tableRow, state: &state) { state in
				var offset: CGFloat = 0
				for (column, cell) in laidOut.enumerated() {
					state.leftInset = inset + offset + padding
					state.cursor = start - padding
					let page = state.pageNumber
					tagged(isHeader ? .tableHeaderCell : .tableDataCell, state: &state) { state in
						drawLines(cell.lines, attributed: cell.attributed, state: &state,
									alignment: table.alignment(forColumn: column), width: widths[column] - 2 * padding)
					}
					if state.pageNumber != page {
						start = contentTop
						bottom = state.cursor
					} else {
						bottom = min(bottom, state.cursor)
					}
					offset += widths[column]
				}
			}
			state.leftInset = inset
			state.cursor = bottom - padding
			return
		}
		ensureSpace(totalHeight, state: &state)

		let rowTop = state.cursor
		let context = state.context

		tagged(.tableRow, state: &state) { state in
			var x = state.originX

			for column in 0..<columnCount {
				let (attributed, lines) = laidOut[column]
				let alignment = table.alignment(forColumn: column)

				// The finalizer supplies column scope for each header cell.
				tagged(
					isHeader ? .tableHeaderCell : .tableDataCell,
					state: &state
				) { state in
					var cellCursor = rowTop - padding

					var placed: [PositionedLine] = []
					for line in lines {
						cellCursor -= line.ascent
						let offset = PDFTextLayout.offset(
							for: line,
							in: widths[column] - padding * 2,
							alignment: alignment
						)
						let origin = x + padding + offset
						placed.append(PositionedLine(line: line, x: origin, baseline: cellCursor))
						cellCursor -= line.descent + line.leading
					}
					drawPageText(placed, attributed: attributed, state: &state)
				}

				x += widths[column]
			}
		}

		state.cursor = rowTop - totalHeight

		// Rules are decoration only; the structure tree already carries the
		// grid, so drawing them inside an artifact keeps them silent.
		tagged(decorationTag, state: &state) { state in
			context.setStrokeColor(PDFPalette.tableRule.cgColor)
			context.setLineWidth(isHeader ? 0.9 : 0.4)
			context.move(to: CGPoint(x: state.originX, y: state.cursor))
			context.addLine(to: CGPoint(
				x: state.originX + widths.reduce(0, +),
				y: state.cursor
			))
			context.strokePath()
		}
	}

	/// Distributes width across columns in proportion to how much text each
	/// holds, with a floor so a narrow column stays readable. Equal columns
	/// would leave a column of one-word values as wide as a column of prose.
	private static func columnWidths(
		for table: ExportTable,
		totalWidth: CGFloat
	) -> [CGFloat] {
		let columnCount = table.columnCount
		guard columnCount > 0 else { return [] }

		var demands = [CGFloat](repeating: 0, count: columnCount)

		func measure(_ cells: [[ExportInline]]) {
			for column in 0..<min(columnCount, cells.count) {
				let length = CGFloat(cells[column].plainText.count)
				demands[column] = max(demands[column], length)
			}
		}

		measure(table.headers)
		for row in table.rows { measure(row) }

		let minimum = max(totalWidth / CGFloat(columnCount) * 0.4, 44)
		let total = demands.reduce(0, +)

		guard total > 0 else {
			return [CGFloat](repeating: totalWidth / CGFloat(columnCount), count: columnCount)
		}

		var widths = demands.map { max(minimum, totalWidth * ($0 / total)) }

		// Proportional shares plus a minimum can exceed the page, so rescale
		// back down to the available width.
		let sum = widths.reduce(0, +)
		if sum > totalWidth {
			let scale = totalWidth / sum
			widths = widths.map { $0 * scale }
		}

		return widths
	}
}

nonisolated enum PDFExportError: LocalizedError, Equatable, Sendable {
	case couldNotCreateDocument
	case contentsPaginationFailed

	var errorDescription: String? {
		switch self {
		case .contentsPaginationFailed:
			return String(localized: "The table of contents could not be paginated. Turn off Include Table of Contents and export again.")
		case .couldNotCreateDocument:
			return String(localized: "Could not create the PDF. Try exporting a shorter document.")
		}
	}
}
