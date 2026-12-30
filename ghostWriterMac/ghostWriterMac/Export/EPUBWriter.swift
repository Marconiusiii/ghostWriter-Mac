import Foundation
import UniformTypeIdentifiers

nonisolated enum EPUBWriter {
	static func write(title: String, document: ExportDocument, resources: ProjectExportResources,
					language: String, style: HTMLExportStyle, attachmentDirectory: URL? = nil) throws -> Data {
		try Task.checkCancellation()
		let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
		let bookTitle = trimmed.isEmpty ? "Document" : trimmed
		let references = document.imageReferences(preservingHTML: true)
		let images = try ImageResources(references, resources: resources)
		let includeTitle = document.compilationSections.isEmpty && document.firstTitleHeadingIndex == nil
		let css: String
		switch style {
		case .standard: css = stylesheet + "\n" + HTMLTemplate.noteLinkStyles
		case .ghostWriter:
			// Keep the palette and relative sizes while allowing the reader's typeface.
			css = HTMLTemplate.exportStylesheet(for: .ghostWriter)
				+ "\nbody { font-family: inherit; padding: 0; margin: 0 5%; }"
		case .theme:
			css = HTMLTemplate.exportStylesheet(for: style) + "\nbody { padding: 0; margin: 0 5%; }"
		case .custom(let text): css = text + "\n" + HTMLTemplate.noteLinkStyles
		case .none: css = ""
		}

		var entries = ["META-INF/container.xml": Data(containerXML.utf8)]
		if !css.isEmpty { entries["OEBPS/style.css"] = Data(css.utf8) }
		for image in images.files {
			entries["OEBPS/" + image.href] = image.data
		}
		let (attachments, supplementary) = try packageAttachments(document.compilationLinkedAssets,
			attachmentDirectory: attachmentDirectory, prefix: "OEBPS/", supplementaryOnly: false, entries: &entries)
		let package = packageDocument(title: bookTitle, language: language, references: references,
			images: images, styled: !css.isEmpty, attachments: attachments, supplementary: supplementary)
		var headingLanguages = [String: String]()
		var builder = ContentBuilder(referenceCounts: FootnoteMark.referenceCounts(in: document),
			imageResources: images, includesInlineStyles: !css.isEmpty)
		var body = ""
		if includeTitle {
			builder.headingCounter = 1
			body = "\t\t<h1 id=\"heading-1\">\(escape(bookTitle))</h1>\n"
		}
		if document.compilationSections.isEmpty {
			body += builder.render(document.blocks)
		} else {
			try $attachmentPaths.withValue(Set(document.compilationLinkedAssets)) {
				for (index, section) in document.compilationSections.enumerated() {
					try Task.checkCancellation()
					let lang = escape(section.language)
					let previous = builder.headingCounter
					body += "\t\t<section epub:type=\"chapter\" id=\"document-\(index + 1)\" lang=\"\(lang)\" xml:lang=\"\(lang)\">\n"
					body += builder.render(Array(document.blocks[section.start..<section.end]), indent: "\t\t\t")
					body += "\t\t</section>\n"
					for offset in previous..<builder.headingCounter {
						headingLanguages["heading-\(offset + 1)"] = section.language
					}
				}
			}
		}
		let navigation = navigationDocument(title: bookTitle, language: language,
			headings: document.headings(startingAt: includeTitle ? 2 : 1), headingLanguages: headingLanguages)
		try Task.checkCancellation()
		let authored = HTMLPresentation.extractStyles(body)
		let content = xhtml(title: bookTitle, language: language, body: authored.body,
			styled: !css.isEmpty, authoredStyles: authored.styles)
		entries["OEBPS/content.opf"] = xmlData(package)
		entries["OEBPS/nav.xhtml"] = xmlData(navigation)
		entries["OEBPS/content.xhtml"] = xmlData(content)
		return try EPUBPackage.create(entries: entries)
	}

	// eBraille 1.0 sections 3.4 and 3.6 prohibit manifest fallbacks. Supplementary
	// files stay in the archive and manifest, outside the reading order.
	static func packageAttachments(_ paths: [String], attachmentDirectory: URL?, prefix: String,
									supplementaryOnly: Bool, entries: inout [String: Data]) throws -> (String, String) {
		var attachments = ""
		var supplementary = ""
		for (index, path) in paths.enumerated() {
			try Task.checkCancellation()
			guard let attachmentDirectory, !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
				throw EPUBExportError.couldNotCreateDocument
			}
			let file = attachmentDirectory.appendingPathComponent(path)
			let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
			entries[prefix + path] = try Data(contentsOf: file, options: .mappedIfSafe)
			let fallback = supplementaryOnly ? "" : " fallback=\"content\""
			attachments += "\t\t<item id=\"linked-\(index)\" href=\"\(escape(path))\" media-type=\"\(escape(type))\"\(fallback)/>\n"
			if supplementaryOnly { continue }
			supplementary += "\t\t<itemref idref=\"linked-\(index)\" linear=\"no\"/>\n"
		}
		return (attachments, supplementary)
	}

	// Strip control characters that XML 1.0 cannot represent, including in code samples.
	static func xmlData(_ text: String) -> Data {
		let valid = text.unicodeScalars.filter {
			switch $0.value {
			case 9, 10, 13, 32...0xD7FF, 0xE000...0xFFFD, 0x10000...0x10FFFF: true
			default: false
			}
		}
		return Data(String(valid).utf8)
	}

	private static let containerXML = """
	<?xml version="1.0" encoding="UTF-8"?>
	<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
		<rootfiles>
			<rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
		</rootfiles>
	</container>
	"""

	private static let stylesheet = """
	body { line-height: 1.5; margin: 0 5%; }
	h1, h2, h3, h4, h5, h6 { line-height: 1.25; }
	code, pre { font-family: monospace; }
	pre { white-space: pre-wrap; overflow-wrap: break-word; background: #f4f4f4; color: #1f1b18; padding: 0.6em; }
	blockquote { border-left: 3px solid #767676; margin-left: 0; padding-left: 1em; }
	table { border-collapse: collapse; width: 100%; }
	th, td { border: 1px solid #767676; padding: 0.3em 0.5em; text-align: left; }
	img { max-width: 100%; height: auto; }
	.task-state { font-style: italic; }
	"""

	private static func packageDocument(title: String, language: String, references: [ExportImage],
										images: ImageResources, styled: Bool, attachments: String, supplementary: String) -> String {
		let identifier = "urn:uuid:\(UUID().uuidString.lowercased())"
		let modified = ISO8601DateFormatter().string(from: Date())
		var manifest = attachments
		if styled {
			manifest += "\t\t<item id=\"style\" href=\"style.css\" media-type=\"text/css\"/>\n"
		}
		for image in images.files {
			manifest += "\t\t<item id=\"\(image.id)\" href=\"\(image.href)\" media-type=\"\(image.mediaType)\"/>\n"
		}
		let embeddedReferences = references.filter { images.hrefBySource[$0.source] != nil }
		let informativeImages = embeddedReferences.filter { !$0.isDecorative }
		let hasVisualContent = !embeddedReferences.isEmpty
		let describedCount = informativeImages.filter {
			!($0.alternativeText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		}.count
		let textIsSufficient = describedCount == informativeImages.count
		let accessModes = hasVisualContent
			? "<meta property=\"schema:accessMode\">textual</meta>\n\t\t<meta property=\"schema:accessMode\">visual</meta>"
			: "<meta property=\"schema:accessMode\">textual</meta>"
		let sufficientMode = textIsSufficient ? "textual" : "textual,visual"
		let alternativeTextFeature = describedCount == 0
			? ""
			: "\n\t\t<meta property=\"schema:accessibilityFeature\">alternativeText</meta>"
		let accessibilitySummary: String
		if informativeImages.isEmpty {
			accessibilitySummary = "Includes structured navigation and a table of contents."
		} else if textIsSufficient {
			accessibilitySummary = "Includes structured navigation, a table of contents, and alternative text for informative images."
		} else {
			accessibilitySummary = "Includes structured navigation and a table of contents. Some informative images do not have alternative text."
		}

		return """
		<?xml version="1.0" encoding="UTF-8"?>
		<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id" xml:lang="\(escape(language))">
			<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
				<dc:identifier id="book-id">\(identifier)</dc:identifier>
				<dc:title>\(escape(title))</dc:title>
				<dc:language>\(escape(language))</dc:language>
				<meta property="dcterms:modified">\(modified)</meta>
				\(accessModes)
				<meta property="schema:accessModeSufficient">\(sufficientMode)</meta>
				<meta property="schema:accessibilityFeature">structuralNavigation</meta>
				<meta property="schema:accessibilityFeature">tableOfContents</meta>\(alternativeTextFeature)
				<meta property="schema:accessibilitySummary">\(escape(accessibilitySummary))</meta>
			</metadata>
			<manifest>
				<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
				<item id="content" href="content.xhtml" media-type="application/xhtml+xml"/>
		\(manifest)	</manifest>
			<spine>
				<itemref idref="content"/>
		\(supplementary)	</spine>
		</package>
		"""
	}

	private static func xhtml(title: String, language: String, body: String, styled: Bool = false,
							authoredStyles: String = "") -> String {
		let lang = escape(language)
		var styles = styled ? "\t\t<link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\"/>\n" : ""
		if !authoredStyles.isEmpty { styles += "\t\t" + authoredStyles + "\n" }
		return """
		<?xml version="1.0" encoding="UTF-8"?>
		<!DOCTYPE html>
		<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="\(lang)" lang="\(lang)">
			<head>
				<meta charset="utf-8"/>
				<title>\(escape(title))</title>
		\(styles)	</head>
			<body>
		\(body)	</body>
		</html>
		"""
	}

	private static func navigationDocument(title: String, language: String, headings: [ExportHeading], headingLanguages: [String: String]) -> String {
		func list(_ nodes: [ExportTableOfContents.Node], indent: String) -> String {
			var items = indent + "<ol>\n"
			if nodes.isEmpty {
				items += indent + "\t<li><a href=\"content.xhtml\">\(escape(title))</a></li>\n"
			}
			for node in nodes {
				let label = node.heading.content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
				let lang = headingLanguages[node.heading.identifier].map { " lang=\"\(escape($0))\" xml:lang=\"\(escape($0))\"" } ?? ""
				items += indent + "\t<li><a\(lang) href=\"content.xhtml#\(node.heading.identifier)\">\(escape(label))</a>"
				if !node.children.isEmpty {
					items += "\n" + list(node.children, indent: indent + "\t\t") + indent + "\t"
				}
				items += "</li>\n"
			}
			return items + indent + "</ol>\n"
		}

		let label = String(localized: "Contents")
		let body = "\t\t<nav epub:type=\"toc\" id=\"toc\">\n\t\t\t<h1>\(escape(label))</h1>\n"
			+ list(ExportTableOfContents.tree(headings), indent: "\t\t\t") + "\t\t</nav>\n"
		return xhtml(title: label, language: language, body: body)
	}

	// The Markdown and authored HTML renderers share this allowlist for the current book only.
	@TaskLocal private static var attachmentPaths: Set<String> = []

	static func safeLinkHref(_ destination: String) -> String? {
		guard let href = MarkdownRenderer.safeLinkDestination(destination),
			href.hasPrefix("#") || URL(string: href)?.scheme != nil ||
			attachmentPaths.contains(String(href.prefix { $0 != "#" && $0 != "?" })) else { return nil }
		return href
	}

	static func escape(_ text: String) -> String {
		MarkdownRenderer.escape(text)
	}

	struct ImageResources {
		struct File {
			let id: String
			let href: String
			let mediaType: String
			let data: Data
		}

		var files: [File] = []
		var hrefBySource: [String: String] = [:]

		init(_ references: [ExportImage], resources: ProjectExportResources) throws {
			let budget = ExportImageResource.Budget()
			var seen = Set<String>()
			var hrefByData = [Data: String]()
			for reference in references where seen.insert(reference.source).inserted {
				try Task.checkCancellation()
				let source = reference.source
				guard let image = resources.embeddedImage(source, budget: budget, publication: true) else {
					resources.unavailableImage(source)
					continue
				}
				if let existing = hrefByData[image.data] {
					hrefBySource[source] = existing
					continue
				}
				let id = "image-\(files.count + 1)"
				let name = image.fileName.replacingOccurrences(of: #"[^A-Za-z0-9._-]"#, with: "_", options: .regularExpression)
				let href = "images/\(id)-\(name)"
				files.append(File(id: id, href: href, mediaType: image.mediaType, data: image.data))
				hrefByData[image.data] = href
				hrefBySource[source] = href
			}
		}
	}

	/// Renders blocks to XHTML. This is deliberately separate from
	/// MarkdownRenderer: EPUB requires well-formed XML, so void elements need
	/// explicit closing and unclosed tags are a hard error rather than
	/// something a browser silently repairs.
	private struct ContentBuilder {
		var headingCounter = 0
		let referenceCounts: [Int: Int]
		let imageResources: ImageResources
		let includesInlineStyles: Bool

		mutating func render(_ blocks: [ExportBlock], indent: String = "\t\t") -> String {
			var output = ""

			let content = referenceCounts.isEmpty ? blocks : FootnoteMark.listBlocks(blocks)
			var inEndnotes = false
			for (index, block) in content.enumerated() {
				if Task.isCancelled { return "" }
				if case .heading = block, index + 1 < content.count,
					case .list(let list) = content[index + 1], let item = list.items.first,
					FootnoteMark.definition(in: item.content) != nil {
					output += indent + "<section epub:type=\"endnotes\">\n"
					inEndnotes = true
				}
				let prefix = inEndnotes ? indent + "\t" : indent
				switch block {
				case .html(let html, _):
					var counter = headingCounter
					output += prefix + AuthoredHTML.rendered(html, headingCounter: &counter, identifiesHeadings: true, xhtml: true, imageSource: { source in
						imageResources.hrefBySource[source]
					})
					output += "\n"
					headingCounter = counter
				case .heading(let level, let content):
					let identifies = !content.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
					if identifies { headingCounter += 1 }
					let clamped = min(max(level, 1), 6)
					let id = identifies ? " id=\"heading-\(headingCounter)\"" : ""
					output += prefix + "<h\(clamped)\(id)>"
						+ inline(content) + "</h\(clamped)>\n"

				case .paragraph(let content):
					guard !content.isEffectivelyEmpty || FootnoteMark.hasReturnLink(content) || containsImage(content) else { continue }
					output += prefix + "<p>" + inline(content) + "</p>\n"

				case .list(let list):
					output += renderList(list, indent: prefix)
					if inEndnotes { output += indent + "</section>\n"; inEndnotes = false }

				case .table(let table):
					output += renderTable(table, indent: prefix)

				case .blockQuote(let children):
					output += prefix + "<blockquote>\n" + render(children, indent: prefix + "\t") + prefix + "</blockquote>\n"

				case .codeBlock(let language, let code):
					let attribute = language.map {
						" class=\"language-\(escape($0))\""
					} ?? ""
					output += prefix + "<pre><code\(attribute)>" + escape(code) + "</code></pre>\n"

				case .thematicBreak:
					output += prefix + "<hr/>\n"
				}
			}

			return output
		}

		mutating func renderList(_ list: ExportList, indent: String) -> String {
			let tag = list.isOrdered ? "ol" : "ul"
			// An ordered list starting somewhere other than one keeps its
			// numbering, so a continued list still reads correctly.
			let startAttribute = list.isOrdered && list.start != 1
				? " start=\"\(list.start)\""
				: ""

			var output = indent + "<\(tag)\(startAttribute)>\n"

			for item in list.items {
				output += indent + "\t<li\(FootnoteMark.listItemAttributes(item))>"
				// Task state is stated in words. A checkbox character would be
				// read as a symbol name or skipped entirely, and this list is
				// not interactive, so a real input would be misleading.
				if let state = item.taskState {
					output += "<span class=\"task-state\">\(escape(state.spokenPrefix))</span> "
				}
				output += FootnoteMark.listItemContent(inline(item.content), item: item)
				if !item.children.isEmpty {
					output += "\n" + render(item.children, indent: indent + "\t\t") + indent + "\t"
				}
				output += "</li>\n"
			}

			return output + indent + "</\(tag)>\n"
		}

		mutating func renderTable(_ table: ExportTable, indent: String) -> String {
			var output = indent + "<table>\n"

			func alignmentStyle(_ column: Int) -> String {
				guard includesInlineStyles else { return "" }
				switch table.alignment(forColumn: column) {
				case .natural: return ""
				case .leading: return " style=\"text-align:left\""
				case .center: return " style=\"text-align:center\""
				case .trailing: return " style=\"text-align:right\""
				}
			}

			if !table.headers.isEmpty, !table.headers.allSatisfy(\.isEffectivelyEmpty) {
				output += indent + "\t<thead>\n" + indent + "\t\t<tr>"
				for (column, cell) in table.headers.enumerated() {
					// scope="col" is what associates a data cell with its
					// column heading when a screen reader reads the table.
					output += "<th scope=\"col\"\(alignmentStyle(column))>"
						+ inline(cell) + "</th>"
				}
				output += "</tr>\n" + indent + "\t</thead>\n"
			}

			if !table.rows.isEmpty {
				output += indent + "\t<tbody>\n"
				for row in table.rows {
					output += indent + "\t\t<tr>"
					for (column, cell) in row.enumerated() {
						output += "<td\(alignmentStyle(column))>" + inline(cell) + "</td>"
					}
					output += "</tr>\n"
				}
				output += indent + "\t</tbody>\n"
			}

			return output + indent + "</table>\n"
		}

		func inline(_ spans: [ExportInline]) -> String {
			var output = ""

			for span in spans {
				switch span {
				case .html(let html, _):
					var counter = 0
					output += AuthoredHTML.rendered(html, headingCounter: &counter, identifiesHeadings: false, xhtml: true, imageSource: { source in
						imageResources.hrefBySource[source]
					})
				case .text(let value):
					output += escape(value)
				case .emphasis(let children):
					output += "<em>" + inline(children) + "</em>"
				case .strong(let children):
					output += "<strong>" + inline(children) + "</strong>"
				case .strikethrough(let children):
					output += "<del>" + inline(children) + "</del>"
				case .underline(let children):
					output += "<u>" + inline(children) + "</u>"
				case .code(let value):
					output += "<code>" + escape(value) + "</code>"
				case .link(let destination, let content):
					let label = inline(content)
					if let href = EPUBWriter.safeLinkHref(destination) {
						output += "<a href=\"\(escape(href))\">" + label + "</a>"
					} else {
						output += label
					}
				case .image(let image):
					output += renderImage(image)
				case .footnote(let mark): output += mark.html(referenceCounts: referenceCounts, epub: true)
				case .lineBreak:
					output += "<br/>"
				}
			}

			return output
		}

		func renderImage(_ image: ExportImage) -> String {
			guard let href = imageResources.hrefBySource[image.source] else {
				guard !image.isDecorative else { return "" }
				return "<span class=\"image-description\">Image: \(escape(image.alternativeText ?? ""))</span>"
			}
			if image.isDecorative { return "<img src=\"\(escape(href))\" alt=\"\"/>" }
			return "<img src=\"\(escape(href))\" alt=\"\(escape(image.alternativeText ?? ""))\"/>"
		}

		private func containsImage(_ spans: [ExportInline]) -> Bool {
			spans.contains { span in
				switch span {
				case .image:
					return true
				case .html(_, let children), .emphasis(let children),
						.strong(let children),
						.strikethrough(let children),
						.underline(let children),
						.link(_, let children):
					return containsImage(children)
				case .text, .code, .footnote, .lineBreak:
					return false
				}
			}
		}
	}
}
