//
//  MarkdownRenderer.swift
//  ghostWriter
//
//  Renders the shared parsed document model as semantic HTML. Keeping parsing
//  in MarkdownDocumentParser means HTML, plain text, EPUB, Word, PDF, and the
//  braille formats agree about the structure of the same Markdown source.
//

import Foundation

nonisolated enum MarkdownRenderer {
	static func html(
		from markdown: String,
		title: String? = nil,
		sourceDirectory: URL? = nil,
		embedLocalImages: Bool = false,
		includesTableOfContents: Bool = false,
		identifiesHeadings: Bool = false,
		project: ProjectRenderResources? = nil,
		export: HTMLExportOutput? = nil,
		exportResources: ProjectExportResources? = nil
	) -> String {
		let resources: (any HTMLResourceResolver)? = export == nil ? project : exportResources
		let document = AuthoredHTML.$resolvingResources.withValue(resources != nil) {
			MarkdownDocumentParser.parse(markdown, preservingHTML: true)
		}
		var styles = ""
		var blocks = document.blocks.compactMap { block -> ExportBlock? in
			if case .html(let html, let fallback) = block {
				let extracted = HTMLPresentation.extractStyles(html)
				styles += extracted.styles
				if extracted.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
				return .html(extracted.body, fallback: fallback)
			}
			return block
		}
		let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

		if !trimmedTitle.isEmpty,
			!containsLevelOneHeading(blocks) {
			blocks.insert(.heading(level: 1, content: [.text(trimmedTitle)]), at: 0)
		}

		var renderer = Renderer(
			referenceCounts: FootnoteMark.referenceCounts(in: document),
			project: resources, sourceDirectory: sourceDirectory, embedLocalImages: embedLocalImages,
			identifiesHeadings: identifiesHeadings || includesTableOfContents,
			formatted: export != nil
		)
		let indent = export == .completeDocument ? "\t\t\t" : ""
		var output: String
		if includesTableOfContents {
			let opening = ExportTableOfContents.openingTitleBlockCount(blocks)
			let headings = Array(ExportDocument(blocks: blocks).headings().dropFirst(opening > 0 ? 1 : 0))
			let introduction = renderer.render(Array(blocks.prefix(opening)), indent: indent)
			let contents = ExportTableOfContents.html(headings, indent: indent)
			let rest = renderer.render(Array(blocks.dropFirst(opening)), indent: indent)
			output = [introduction, contents, rest].filter { !$0.isEmpty }.joined(separator: "\n")
		} else {
			output = renderer.render(blocks, indent: indent)
		}

		if document.blocks.isEmpty {
			if !output.isEmpty { output += renderer.newline }
			output += indent + "<p class=\"empty-state\">This document is empty.</p>"
		}
		if export == .contentOnly && !styles.isEmpty && !output.isEmpty { styles += "\n" }
		return styles + output
	}

	static func compilationHTML(_ document: ExportDocument, resources: ProjectExportResources,
								output: HTMLExportOutput, includesTableOfContents: Bool) throws -> String {
		// One renderer keeps heading numbers, image limits and footnote links continuous.
		var renderer = Renderer(referenceCounts: FootnoteMark.referenceCounts(in: document),
			project: resources, embedLocalImages: false, identifiesHeadings: true, formatted: true)
		let indent = output == .completeDocument ? "\t\t\t" : ""
		let inner = indent + "\t"
		var lines = [String]()
		for (index, section) in document.compilationSections.enumerated() {
			try Task.checkCancellation()
			lines.append(indent + "<section id=\"document-\(index + 1)\" lang=\"\(escape(section.language))\">")
			let blocks = Array(document.blocks[section.start..<section.end])
			if index == 0 && includesTableOfContents {
				let opening = ExportTableOfContents.openingTitleBlockCount(blocks)
				let headings = Array(document.headings().dropFirst(opening > 0 ? 1 : 0))
				lines.append(renderer.render(Array(blocks.prefix(opening)), indent: inner))
				lines.append(ExportTableOfContents.html(headings, indent: inner))
				lines.append(renderer.render(Array(blocks.dropFirst(opening)), indent: inner))
			} else {
				lines.append(renderer.render(blocks, indent: inner))
			}
			lines.append(indent + "</section>")
		}
		return lines.filter { !$0.isEmpty }.joined(separator: "\n")
	}

	private static func containsLevelOneHeading(_ blocks: [ExportBlock]) -> Bool {
		blocks.contains { block in
			switch block {
			case .html(_, let fallback): return containsLevelOneHeading(fallback)
			case .heading(let level, _):
				return level == 1
			case .blockQuote(let children):
				return containsLevelOneHeading(children)
			case .list(let list):
				return list.items.contains { containsLevelOneHeading($0.children) }
			case .paragraph, .table, .codeBlock, .thematicBreak:
				return false
			}
		}
	}

	static func escape(_ text: String) -> String {
		var escaped = ""
		escaped.reserveCapacity(text.count)
		for character in text {
			switch character {
			case "&": escaped += "&amp;"
			case "<": escaped += "&lt;"
			case ">": escaped += "&gt;"
			case "\"": escaped += "&quot;"
			case "'": escaped += "&#39;"
			default: escaped.append(character)
			}
		}
		return escaped
	}

	/// Links remain active only for destinations appropriate to a shared web
	/// document. Unsafe or active schemes are rendered as ordinary link text.
	static func safeLinkDestination(_ destination: String) -> String? {
		let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty,
				!trimmed.hasPrefix("//"),
				!trimmed.unicodeScalars.contains(where: { $0.value < 0x20 }) else {
			return nil
		}
		if trimmed.hasPrefix("#") { return trimmed }

		guard let url = URL(string: trimmed) else { return nil }
		guard let scheme = url.scheme?.lowercased() else {
			return trimmed.hasPrefix("/") ? nil : trimmed
		}
		return ["https", "http", "mailto", "tel", "sms"].contains(scheme)
			? trimmed
			: nil
	}

	static func safeRemoteImageSource(_ source: String) -> String? {
		let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let url = URL(string: trimmed),
				let scheme = url.scheme?.lowercased(),
				scheme == "https" || scheme == "http" else {
			return nil
		}
		return trimmed
	}

	private struct Renderer {
		let imageBudget = ExportImageResource.Budget()
		let referenceCounts: [Int: Int]
		let project: (any HTMLResourceResolver)?
		var sourceDirectory: URL?
		var embedLocalImages: Bool
		var identifiesHeadings = false
		var headingCounter = 0

		// Only add whitespace at generated block boundaries. An inline span,
		// authored HTML or preformatted code can contain significant whitespace.
		let formatted: Bool
		var newline: String { formatted ? "\n" : "" }
		private var tab: String { formatted ? "\t" : "" }

		mutating func render(_ blocks: [ExportBlock], indent: String) -> String {
			let content = referenceCounts.isEmpty ? blocks : FootnoteMark.listBlocks(blocks)
			return content.compactMap { block -> String? in
				let html = render(block, indent: indent)
				return html.isEmpty ? nil : indent + html
			}.joined(separator: newline)
		}

		private mutating func render(_ block: ExportBlock, indent: String) -> String {
			switch block {
			case .html(let html, _):
				var counter = headingCounter
				let result = AuthoredHTML.rendered(html, headingCounter: &counter, identifiesHeadings: identifiesHeadings, project: project, imageSource: imageSource)
				headingCounter = counter
				return result
			case .heading(let level, let content):
				if !content.isEffectivelyEmpty { headingCounter += 1 }
				let id = identifiesHeadings && !content.isEffectivelyEmpty ? " id=\"heading-\(headingCounter)\"" : ""
				return "<h\(level)\(id)>\(inline(content))</h\(level)>"
			case .paragraph(let content):
				let body = inline(content)
				return body.isEmpty ? "" : "<p>\(body)</p>"
			case .list(let list):
				return renderList(list, indent: indent)
			case .table(let table):
				return renderTable(table, indent: indent)
			case .blockQuote(let children):
				let body = render(children, indent: indent + tab)
				return "<blockquote>" + newline + body + newline + indent + "</blockquote>"
			case .codeBlock(let language, let code):
				let languageClass = language.flatMap(safeLanguageClass)
					.map { " class=\"language-\($0)\"" } ?? ""
				return "<pre><code\(languageClass)>\(MarkdownRenderer.escape(code))</code></pre>"
			case .thematicBreak:
				return "<hr>"
			}
		}

		private mutating func renderList(_ list: ExportList, indent: String) -> String {
			let tag = list.isOrdered ? "ol" : "ul"
			var attributes = list.isOrdered && list.start != 1
				? " start=\"\(list.start)\""
				: ""
			if list.items.contains(where: { $0.taskState != nil }) {
				attributes += " class=\"contains-task-list\""
			}

			let itemIndent = indent + tab
			let items = list.items.map { item -> String in
				let itemClass = item.taskState == nil ? "" : " class=\"task-list-item\""
				let taskPrefix: String
				if let state = item.taskState {
					let completedClass = state == .completed ? " completed" : ""
					taskPrefix = "<span class=\"task-indicator\(completedClass)\"></span>"
						+ "<span class=\"task-status\">\(state.spokenPrefix)</span> "
				} else {
					taskPrefix = ""
				}
				let text = FootnoteMark.listItemContent(inline(item.content), item: item)
				let start = itemIndent + "<li\(itemClass)\(FootnoteMark.listItemAttributes(item))>"
				if item.children.isEmpty { return start + taskPrefix + text + "</li>" }
				let children = render(item.children, indent: itemIndent + tab)
				return start + taskPrefix + text + newline + children + newline + itemIndent + "</li>"
			}.joined(separator: newline)

			return "<\(tag)\(attributes)>" + newline + items + newline + indent + "</\(tag)>"
		}

		private func renderTable(_ table: ExportTable, indent: String) -> String {
			guard table.columnCount > 0 else { return "" }
			let section = newline + indent + tab
			let row = section + tab
			let cell = row + tab
			var output = "<div class=\"table-scroll\"><table>"

			func appendRow(_ cells: [[ExportInline]], header: Bool) {
				let tag = header ? "th" : "td"
				let scope = header ? " scope=\"col\"" : ""
				output += row + "<tr>"
				for column in 0..<table.columnCount {
					let value = column < cells.count ? inline(cells[column]) : ""
					let alignment = alignmentClass(table.alignment(forColumn: column))
					output += cell + "<\(tag)\(scope)\(alignment)>\(value)</\(tag)>"
				}
				output += row + "</tr>"
			}

			if !table.headers.isEmpty, !table.headers.allSatisfy(\.isEffectivelyEmpty) {
				output += section + "<thead>"
				appendRow(table.headers, header: true)
				output += section + "</thead>"
			}
			if !table.rows.isEmpty {
				output += section + "<tbody>"
				for cells in table.rows { appendRow(cells, header: false) }
				output += section + "</tbody>"
			}
			return output + newline + indent + "</table></div>"
		}

		private func alignmentClass(_ alignment: ExportAlignment) -> String {
			switch alignment {
			case .natural: return ""
			case .leading: return " class=\"align-leading\""
			case .center: return " class=\"align-center\""
			case .trailing: return " class=\"align-trailing\""
			}
		}

		private func inline(_ spans: [ExportInline]) -> String {
			spans.map { span in
				switch span {
				case .html(let html, _):
					var count = 0
					return AuthoredHTML.rendered(html, headingCounter: &count, identifiesHeadings: false, project: project, imageSource: imageSource)
				case .text(let value):
					return MarkdownRenderer.escape(value)
				case .emphasis(let children):
					return "<em>\(inline(children))</em>"
				case .strong(let children):
					return "<strong>\(inline(children))</strong>"
				case .strikethrough(let children):
					return "<del>\(inline(children))</del>"
				case .underline(let children):
					return "<u>\(inline(children))</u>"
				case .code(let value):
					return "<code>\(MarkdownRenderer.escape(value))</code>"
				case .link(let destination, let content):
					let label = inline(content)
					let target = project.map { $0.link(destination) } ?? MarkdownRenderer.safeLinkDestination(destination)
					guard let href = target else {
						return label
					}
					return "<a href=\"\(MarkdownRenderer.escape(href))\">\(label)</a>"
				case .image(let image):
					return renderImage(image)
				case .footnote(let mark): return mark.html(referenceCounts: referenceCounts)
				case .lineBreak:
					return "<br>"
				}
			}.joined()
		}

		private func imageSource(_ source: String) -> String? {
			if let project { return project.image(source, budget: imageBudget) }
			if let resource = ExportImageResource.resolveManagedAsset(
				source: source, sourceDirectory: sourceDirectory, budget: imageBudget
			) {
				return embedLocalImages ? "data:\(resource.mediaType);base64,\(resource.data.base64EncodedString())" : source
			}
			return MarkdownRenderer.safeRemoteImageSource(source)
		}

		private func renderImage(_ image: ExportImage) -> String {
			let source = imageSource(image.source)
			if source == nil, let fallback = project?.fallback(image.source, alt: image.alternativeText, tactile: image.isTactile) {
				return fallback
			}
			if image.isTactile {
				return renderTactileGraphic(image, source: source)
			}
			guard let source else { return imageFallback(image) }
			let alt = MarkdownRenderer.escape(image.alternativeText ?? "")
			let title = image.title.map {
				" title=\"\(MarkdownRenderer.escape($0))\""
			} ?? ""
			return "<img src=\"\(MarkdownRenderer.escape(source))\" alt=\"\(alt)\"\(title)>"
		}

		private func renderTactileGraphic(
			_ image: ExportImage,
			source: String?
		) -> String {
			let description = image.alternativeText?
				.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			let caption = description.isEmpty
				? "Tactile graphic"
				: "Tactile graphic: \(description)"
			let escapedCaption = MarkdownRenderer.escape(caption)

			guard let source else {
				return "<span class=\"image-fallback\">\(escapedCaption)</span>"
			}
			let title = image.title.map {
				" title=\"\(MarkdownRenderer.escape($0))\""
			} ?? ""
			return "<figure class=\"tactile-graphic\">"
				+ "<img src=\"\(MarkdownRenderer.escape(source))\" alt=\"\"\(title)>"
				+ "<figcaption>\(escapedCaption)</figcaption></figure>"
		}

		private func imageFallback(_ image: ExportImage) -> String {
			guard let alternativeText = image.alternativeText,
					!alternativeText.isEmpty else { return "" }
			return "<span class=\"image-fallback\">Image: "
				+ "\(MarkdownRenderer.escape(alternativeText))</span>"
		}

		private func safeLanguageClass(_ language: String) -> String? {
			let allowed = CharacterSet.alphanumerics.union(
				CharacterSet(charactersIn: "_+-")
			)
			guard !language.isEmpty,
					language.unicodeScalars.allSatisfy(allowed.contains) else {
				return nil
			}
			return language
		}
	}
}
