import Foundation

nonisolated enum EBrailleWriter {

	static func write(
		title: String,
		markdown: String,
		metadata: EBrailleMetadata,
		translator: BrailleTranslator,
		resources: ProjectExportResources,
		documentLanguage: String = "",
		preparedDocument: ExportDocument? = nil,
		attachmentDirectory: URL? = nil
	) async throws -> Data {
		try Task.checkCancellation()
		if let message = metadata.validationMessage {
			throw EBrailleExportError.invalidMetadata(message)
		}
		let document = preparedDocument ?? MarkdownDocumentParser.parse(markdown)
		let references = document.images
		for image in references where image.isTactile {
			guard image.alternativeText?.trimmingCharacters(in: .whitespacesAndNewlines)
				.isEmpty == false else {
				throw EBrailleExportError.tactileGraphicNeedsDescription(image.source)
			}
		}
		let imageResources = try EPUBWriter.ImageResources(references, resources: resources)
		guard !resources.referencesDestination else { throw DocumentExporter.Failure.sameFile }
		var tactileHrefs = Set<String>()
		for image in references where image.isTactile {
			guard let href = imageResources.hrefBySource[image.source] else {
				throw EBrailleExportError.missingTactileGraphic(image.source)
			}
			tactileHrefs.insert(href)
		}

		let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
		let bookTitle = trimmedTitle.isEmpty ? "Document" : trimmedTitle

		let printLanguage = DocumentLanguage.resolvedTag(documentLanguage)
		let language = BrailleLanguageTag.brailleTag(
			from: metadata.grade.languageTag,
			regionFrom: printLanguage
		)
		let identifier = "urn:uuid:\(UUID().uuidString.lowercased())"

		var translations = TranslationTable()
		try await translations.gather(
			from: document,
			title: bookTitle,
			grade: metadata.grade,
			language: documentLanguageForBrailleTag(language),
			translator: translator
		)

		var entries: [String: Data] = [:]
		entries["mimetype"] = Data("application/epub+zip".utf8)
		entries["META-INF/container.xml"] = Data(containerXML.utf8)

		let (attachments, _) = try EPUBWriter.packageAttachments(document.compilationLinkedAssets,
			attachmentDirectory: attachmentDirectory, prefix: "", supplementaryOnly: true, entries: &entries)
		entries["package.opf"] = EPUBWriter.xmlData(packageDocument(
			title: bookTitle,
			identifier: identifier,
			printLanguage: printLanguage,
			language: language,
			metadata: metadata,
			images: imageResources.files,
			tactileHrefs: tactileHrefs,
			attachments: attachments
		))

		let includeTitle = document.compilationSections.isEmpty && document.firstTitleHeadingIndex == nil
			&& !startsWithMatchingHeading(document, title: bookTitle)
		entries["index.html"] = EPUBWriter.xmlData(navigationDocument(
			title: bookTitle,
			language: language,
			document: document,
			translations: translations,
			includeTitleHeading: includeTitle
		))

		entries["style.css"] = Data(stylesheet.utf8)

		entries["content.xhtml"] = EPUBWriter.xmlData(contentDocument(
			title: bookTitle,
			language: language,
			document: document,
			translations: translations,
			includeTitleHeading: includeTitle,
			imageResources: imageResources
		))

		for image in imageResources.files {
			entries[image.href] = image.data
		}

		try Task.checkCancellation()
		return try EPUBPackage.create(entries: entries)
	}

	private static func startsWithMatchingHeading(
		_ document: ExportDocument,
		title: String
	) -> Bool {
		guard case .heading(_, let content)? = document.blocks.first else { return false }
		return content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
			.caseInsensitiveCompare(title) == .orderedSame
	}

	// MARK: - Translation

	private struct TranslationTable {
		private var braille: [BrailleTranslationInput: String] = [:]

		mutating func gather(
			from document: ExportDocument,
			title: String,
			grade: BrailleGrade,
			language: String,
			translator: BrailleTranslator
		) async throws {
			var inputs = Set<BrailleTranslationInput>()
			inputs.insert(BrailleTranslationInput(text: title))
			Self.collect(document.blocks, language: language, into: &inputs)

			for input in inputs {
				try Task.checkCancellation()
				if input.text.allSatisfy(\.isWhitespace) {
					braille[input] = String(repeating: "\u{2800}", count: input.text.count)
					continue
				}
				braille[input] = try await translator.translate(input, grade: grade)
			}
		}

		func callAsFunction(_ text: String) -> String {
			self(BrailleTranslationInput(text: text))
		}

		func callAsFunction(_ input: BrailleTranslationInput) -> String {
			braille[input] ?? ""
		}

		private static func collect(
			_ blocks: [ExportBlock],
			language: String,
			into inputs: inout Set<BrailleTranslationInput>
		) {
			for block in blocks {
				switch block {
				case .heading(_, let content):
					inputs.insert(BrailleTranslationInput(text: content.plainText))
					collect(inline: content, language: language, into: &inputs)
				case .paragraph(let content):
					collect(inline: content, language: language, into: &inputs)
				case .list(let list):
					for (offset, item) in list.items.enumerated() {
						if list.isOrdered {
							inputs.insert(BrailleTranslationInput(text: "\(list.start + offset)."))
						}
						if let state = item.taskState {
							inputs.insert(BrailleTranslationInput(text: state.spokenPrefix(for: language)))
						}
						collect(inline: item.content, language: language, into: &inputs)
						collect(item.children, language: language, into: &inputs)
					}
				case .table(let table):
					for cell in table.headers { collect(inline: cell, language: language, into: &inputs) }
					for row in table.rows {
						for cell in row { collect(inline: cell, language: language, into: &inputs) }
					}
				case .html(_, let children), .blockQuote(let children):
					collect(children, language: language, into: &inputs)
				case .codeBlock(_, let code):
					inputs.insert(BrailleInlineTranslation.styledInput(code, adding: .noContract))
				case .thematicBreak:
					continue
				}
			}
		}

		private static func collect(
			inline spans: [ExportInline], language: String,
			into inputs: inout Set<BrailleTranslationInput>
		) {
			for unit in BrailleInlineTranslation.inlineUnits(spans, noteLanguage: language) {
				switch unit {
				case .text(let input), .link(_, let input):
					inputs.insert(input)
				case .note(let piece): inputs.insert(BrailleTranslationInput(text: piece.text))
				case .image(let image):
					if let alternative = image.alternativeText {
						inputs.insert(BrailleTranslationInput(text: alternative))
					}
				case .lineBreak:
					break
				}
			}
		}

	}

	// MARK: - Package parts

	private static let containerXML = """
	<?xml version="1.0" encoding="UTF-8"?>
	<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
		<rootfiles>
			<rootfile full-path="package.opf" media-type="application/oebps-package+xml"/>
		</rootfiles>
	</container>
	"""

	private static let stylesheet = """
	body { margin: 0; }

	/* A simple heading hierarchy that does not constrain font or cell size. */
	h1 { text-align: center; margin: 1em 0; }
	h2 { margin: 1em 0 0 0; padding-left: 4ch; }
	h3, h4, h5, h6 { margin: 1em 0 0 0; padding-left: 6ch; }

	/* Body paragraphs are 3-1: first line in cell 3, runover in cell 1. */
	p { margin: 0; text-indent: 2ch; }

	/* List-specific start and common runover margins are written inline after
		the complete nested list tree is inspected. */
	ol, ul { margin: 1em 0; padding-left: 0; list-style-type: none; }
	li { margin: 0; }
	li ol, li ul { margin-top: 0; margin-bottom: 0; }

	/* Displayed material sits two cells in from the surrounding margin. */
	blockquote { margin: 1em 0; padding-left: 2ch; }

	/* Preformatted text keeps its own line breaks rather than reflowing. */
	pre { margin: 1em 0; padding-left: 2ch; white-space: pre-wrap; }

	table { border-collapse: collapse; }
	td, th { padding: 0 1ch 0 0; text-align: left; vertical-align: top; }
	"""

	private static func packageDocument(
		title: String,
		identifier: String,
		printLanguage: String,
		language: String,
		metadata: EBrailleMetadata,
		images: [EPUBWriter.ImageResources.File],
		tactileHrefs: Set<String>,
		attachments: String
	) -> String {
		let contentProperties = images.contains { $0.mediaType == "image/svg+xml" } ? " properties=\"svg\"" : ""
		let manifestImages = images.map { image in
			"<item id=\"\(image.id)\" href=\"\(image.href)\" media-type=\"\(image.mediaType)\"/>"
		}.joined(separator: "\n\t\t")

		let modified = ISO8601DateFormatter().string(from: Date())

		let tactileImages = images.filter { tactileHrefs.contains($0.href) }
		let tactileGraphics: String
		if tactileImages.isEmpty {
			tactileGraphics = "none"
		} else {
			let names = tactileImages.reduce(into: [String: Int]()) { counts, image in
				let name: String
				switch image.mediaType {
				case "image/jpeg": name = "JPG"
				case "image/png": name = "PNG"
				case "image/svg+xml": name = "SVG"
				default: return
				}
				counts[name, default: 0] += 1
			}
			let stableOrder = ["JPG", "PNG", "SVG"]
			tactileGraphics = names.keys.sorted {
				let left = names[$0, default: 0]
				let right = names[$1, default: 0]
				if left != right { return left > right }
				return stableOrder.firstIndex(of: $0)! < stableOrder.firstIndex(of: $1)!
			}.joined(separator: ", ")
		}

		let producers = metadata.effectiveProducers.map { producer in
			"<meta property=\"a11y:producer\">\(escape(producer))</meta>"
		}.joined(separator: "\n")

		let recommended = [
			("dc:source", metadata.source),
			("dc:publisher", metadata.publisher),
			("dc:rights", metadata.rights),
			("dc:subject", metadata.subject),
			("dc:description", metadata.descriptionText),
		].compactMap { name, value -> String? in
			let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
			guard !trimmed.isEmpty else { return nil }
			return "<\(name)>\(escape(trimmed))</\(name)>"
		}
		+ [metadata.educationLevel].compactMap { value -> String? in
			let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
			guard !trimmed.isEmpty else { return nil }
			return "<meta property=\"dcterms:educationLevel\">\(escape(trimmed))</meta>"
		}

		let recommendedBlock = recommended.isEmpty
			? ""
			: "\n\t\t" + recommended.joined(separator: "\n\t\t")

		return """
		<?xml version="1.0" encoding="UTF-8"?>
		<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id" xml:lang="\(escape(printLanguage))">
			<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
				<dc:identifier id="pub-id">\(escape(identifier))</dc:identifier>
				<dc:title xml:lang="\(escape(printLanguage))">\(escape(title))</dc:title>
				<dc:creator>\(escape(metadata.effectiveCreator))</dc:creator>
				<dc:language>\(escape(language))</dc:language>
				<dc:format>\(EBrailleMetadata.formatIdentifier)</dc:format>
				<dc:date>\(modified)</dc:date>
				<meta property="dcterms:dateCopyrighted">\(escape(metadata.effectiveCopyrightYear ?? ""))</meta>
				<meta property="dcterms:modified">\(modified)</meta>
				<meta property="a11y:brailleCellType">\(EBrailleMetadata.cellType)</meta>
				<meta property="a11y:brailleSystem">\(escape(metadata.grade.systemName))</meta>
				<meta property="a11y:completeTranscription">\(metadata.isCompleteTranscription)</meta>
				<meta property="a11y:tactileGraphics">\(escape(tactileGraphics))</meta>
				\(producers)\(recommendedBlock)
				<meta property="schema:accessMode">tactile</meta>
				<meta property="schema:accessModeSufficient">tactile</meta>
				<meta property="schema:accessibilityFeature">braille</meta>
				<meta property="schema:accessibilityFeature">structuralNavigation</meta>
				<meta property="schema:accessibilityFeature">tableOfContents</meta>
				<meta property="schema:accessibilityHazard">none</meta>
				<meta property="schema:accessibilitySummary">\(escape(accessibilitySummary(for: metadata.grade)))</meta>
			</metadata>
			<manifest>
				<item id="nav" href="index.html" media-type="application/xhtml+xml" properties="nav"/>
				<item id="content" href="content.xhtml" media-type="application/xhtml+xml"\(contentProperties)/>
				<item id="style" href="style.css" media-type="text/css"/>
				\(manifestImages)
		\(attachments)	</manifest>
			<spine>
				<itemref idref="content"/>
			</spine>
		</package>
		"""
	}

	private static func accessibilitySummary(for grade: BrailleGrade) -> String {
		if grade.languageTag == "nl" {
			return "Nederlands brailledocument met semantische opmaak voor koppen, lijsten, links en tabellen, gemaakt op basis van Markdown."
		}
		if grade.languageTag == "de" {
			return "Deutsches Braille-Dokument mit semantischen Überschriften, Listen, Links und Tabellen, aus Markdown erstellt."
		}
		if grade.languageTag == "es" {
			return "Documento en braille español con encabezados semánticos, listas, enlaces y marcado de tablas, generado a partir de Markdown."
		}
		return "Unified English Braille document with semantic headings, lists, links, and table markup, generated from Markdown."
	}

	private static func navigationDocument(
		title: String,
		language: String,
		document: ExportDocument,
		translations: TranslationTable,
		includeTitleHeading: Bool
	) -> String {
		let headings = document.headings(startingAt: includeTitleHeading ? 2 : 1)
		let items = navigationList(headings, translations: translations)
		let contents = items.isEmpty
			? "<ol>\n<li><a href=\"content.xhtml\">\(escape(translations(title)))</a></li>\n</ol>"
			: items

		return """
		<?xml version="1.0" encoding="UTF-8"?>
		<!DOCTYPE html>
		<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="\(escape(language))" lang="\(escape(language))">
			<head>
				<meta charset="utf-8"/>
				<title>\(escape(translations(title)))</title>
				<link rel="publication" href="package.opf" type="application/oebps-package+xml"/>
			</head>
			<body>
				<nav epub:type="toc" id="toc" role="doc-toc">
					\(contents)
				</nav>
			</body>
		</html>
		"""
	}

	private final class NavigationNode {
		let heading: ExportHeading
		var children: [NavigationNode] = []

		init(_ heading: ExportHeading) {
			self.heading = heading
		}
	}

	private static func navigationList(
		_ headings: [ExportHeading],
		translations: TranslationTable
	) -> String {
		var roots: [NavigationNode] = []
		var stack: [NavigationNode] = []
		for heading in headings {
			while let last = stack.last, last.heading.level >= heading.level {
				stack.removeLast()
			}
			let node = NavigationNode(heading)
			if let parent = stack.last { parent.children.append(node) } else { roots.append(node) }
			stack.append(node)
		}

		func render(_ nodes: [NavigationNode]) -> String {
			guard !nodes.isEmpty else { return "" }
			let items = nodes.map { node in
				let label = translations(BrailleTranslationInput(text: node.heading.content.plainText))
				return "<li><a href=\"content.xhtml#\(node.heading.identifier)\">\(escape(label))</a>\(render(node.children))</li>"
			}.joined(separator: "\n")
			return "<ol>\n\(items)\n</ol>"
		}
		return render(roots)
	}

	private static func contentDocument(
		title: String,
		language: String,
		document: ExportDocument,
		translations: TranslationTable,
		includeTitleHeading: Bool,
		imageResources: EPUBWriter.ImageResources
	) -> String {
		var builder = ContentBuilder(
			translations: translations,
			imageResources: imageResources,
			language: documentLanguageForBrailleTag(language)
		)
		var body = ""

		if includeTitleHeading {
			builder.headingCounter += 1
			body += "<h1 id=\"heading-\(builder.headingCounter)\">"
				+ escape(translations(title)) + "</h1>\n"
		}

		if document.compilationSections.isEmpty {
			body += builder.render(document.blocks)
		} else {
			for (index, section) in document.compilationSections.enumerated() {
				body += "<section id=\"document-\(index + 1)\" epub:type=\"chapter\">\n"
				body += builder.render(Array(document.blocks[section.start..<section.end]))
				body += "</section>\n"
			}
		}

		return """
		<?xml version="1.0" encoding="UTF-8"?>
		<!DOCTYPE html>
		<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="\(escape(language))" lang="\(escape(language))">
			<head>
				<meta charset="utf-8"/>
				<title>\(escape(translations(title)))</title>
				<link rel="stylesheet" type="text/css" href="style.css"/>
			</head>
			<body>
				\(body)
			</body>
		</html>
		"""
	}

	private struct ContentBuilder {
		let translations: TranslationTable
		let imageResources: EPUBWriter.ImageResources
		let language: String
		var headingCounter = 0

		mutating func render(_ blocks: [ExportBlock]) -> String {
			var output = ""

			for block in blocks {
				switch block {
				case .heading(let level, let content):
					guard !content.isEffectivelyEmpty else { continue }
					headingCounter += 1
					let clamped = min(max(level, 1), 6)
					output += "<h\(clamped) id=\"heading-\(headingCounter)\">"
						+ inline(content) + "</h\(clamped)>\n"

				case .paragraph(let content):
					guard !content.isEffectivelyEmpty || FootnoteMark.hasReturnLink(content) else { continue }
					output += "<p>" + inline(content) + "</p>\n"

				case .list(let list):
					output += renderList(list)

				case .table(let table):
					output += renderTable(table)

				case .html(_, let children):
					output += render(children)
				case .blockQuote(let children):
					output += "<blockquote>\n" + render(children) + "</blockquote>\n"

				case .codeBlock(_, let code):
					let input = BrailleInlineTranslation.styledInput(code, adding: .noContract)
					output += "<pre>" + escape(translations(input)) + "</pre>\n"

				case .thematicBreak:
					output += "<hr/>\n"
				}
			}

			return output
		}

		mutating func renderList(
			_ list: ExportList,
			depth: Int = 0,
			commonRunover: Int? = nil
		) -> String {
			let tag = list.isOrdered ? "ol" : "ul"
			let runover = commonRunover ?? deepestLevel(in: list) * 2
			let listStyle = depth == 0
				? ""
				: " style=\"margin-left: -\(runover)ch; padding-left: 0\""
			var output = "<\(tag)\(listStyle)>\n"

			for (offset, item) in list.items.enumerated() {
				let start = depth * 2
				output += "<li style=\"padding-left: \(runover)ch; text-indent: \(start - runover)ch\">"

				if list.isOrdered {
					output += escape(translations("\(list.start + offset)."))
				} else if DocumentLanguage.baseLanguage(of: language) == "nl" {
					output += "\u{2824}"
				} else {
					output += "\u{2838}\u{2832}"
				}
				output += Self.brailleSpace

				if let state = item.taskState {
					output += escape(translations(state.spokenPrefix(for: language))) + Self.brailleSpace
				}
				output += inline(item.content)
				if !item.children.isEmpty {
					output += "\n"
					for child in item.children {
						if case .list(let nested) = child {
							output += renderList(
								nested,
								depth: depth + 1,
								commonRunover: runover
							)
						} else {
							output += render([child])
						}
					}
				}
				output += "</li>\n"
			}

			return output + "</\(tag)>\n"
		}

		private func deepestLevel(in list: ExportList) -> Int {
			var deepest = 1
			for item in list.items {
				for child in item.children {
					if case .list(let nested) = child {
						deepest = max(deepest, 1 + deepestLevel(in: nested))
					}
				}
			}
			return deepest
		}

		mutating func renderTable(_ table: ExportTable) -> String {
			var output = "<table>\n"

			if !table.headers.isEmpty, !table.headers.allSatisfy(\.isEffectivelyEmpty) {
				output += "<thead>\n<tr>"
				for cell in table.headers {
					output += "<th scope=\"col\">" + inline(cell) + "</th>"
				}
				output += "</tr>\n</thead>\n"
			}

			if !table.rows.isEmpty {
				output += "<tbody>\n"
				for row in table.rows {
					output += "<tr>"
					for cell in row {
						output += "<td>" + inline(cell) + "</td>"
					}
					output += "</tr>"
					output += "\n"
				}
				output += "</tbody>\n"
			}

			return output + "</table>\n"
		}

		static let brailleSpace = "\u{2800}"

		func inline(_ spans: [ExportInline]) -> String {
			var output = ""

			for unit in BrailleInlineTranslation.inlineUnits(spans, noteLanguage: language) {
				switch unit {
				case .text(let input):
					output += escape(translations(input))
				case .link(let destination, let input):
					let label = escape(translations(input))
					if let href = EPUBWriter.safeLinkHref(destination) {
						output += "<a href=\"\(escape(href))\">" + label + "</a>"
					} else {
						output += label
					}
				case .note(let piece):
					let label = escape(translations(piece.text))
					let id = piece.id.map { " id=\"\($0)\"" } ?? ""
					if let href = piece.href {
						output += "<a\(id) href=\"\(href)\">\(label)</a>"
					} else {
						output += "<span\(id)>\(label)</span>"
					}
				case .image(let image):
					output += renderImage(image)
				case .lineBreak:
					output += "<br/>"
				}
			}

			return output
		}

		func renderImage(_ image: ExportImage) -> String {
			guard let href = imageResources.hrefBySource[image.source] else {
				guard !image.isDecorative,
						let alternative = image.alternativeText else { return "" }
				return "<span class=\"image-description\">\(escape(translations(alternative)))</span>"
			}
			if image.isDecorative { return "<img src=\"\(escape(href))\" alt=\"\"/>" }
			let alternative = image.alternativeText.map { translations($0) } ?? ""
			let classification = image.isTactile ? " class=\"tactile-graphic\"" : ""
			return "<img\(classification) src=\"\(escape(href))\" alt=\"\(escape(alternative))\"/>"
		}
	}

	private static func documentLanguageForBrailleTag(_ tag: String) -> String {
		tag.replacingOccurrences(of: "-Brai", with: "")
	}

	private static func escape(_ text: String) -> String {
		EPUBWriter.escape(text)
	}
}

nonisolated enum EBrailleExportError: LocalizedError, Equatable, Sendable {
	case invalidMetadata(String)
	case tactileGraphicNeedsDescription(String)
	case missingTactileGraphic(String)

	var errorDescription: String? {
		switch self {
		case .invalidMetadata(let message): return message
		case .tactileGraphicNeedsDescription(let source):
			return String(localized: "Add a description to the tactile graphic \(source) before exporting.")
		case .missingTactileGraphic(let source):
			return String(localized: "The tactile graphic \(source) could not be read. Choose a valid SVG, PNG, or JPG file.")
		}
	}
}
