import Foundation

/// Shared heading hierarchy for generated contents. Skipped levels never create
/// empty list items; a heading nests under the nearest preceding lower level.
nonisolated enum ExportTableOfContents {
	struct Node {
		var heading: ExportHeading
		var children: [Node] = []
	}

	static func tree(_ headings: [ExportHeading]) -> [Node] {
		var index = 0
		func level(parent: Int) -> [Node] {
			var result: [Node] = []
			while index < headings.count, headings[index].level > parent {
				let heading = headings[index]
				index += 1
				result.append(Node(heading: heading, children: level(parent: heading.level)))
			}
			return result
		}
		return level(parent: 0)
	}

	static func openingTitleBlockCount(_ blocks: [ExportBlock]) -> Int {
		for (index, block) in blocks.enumerated() {
			if case .heading(1, let content) = block { return content.isEffectivelyEmpty ? 0 : index + 1 }
			if case .html(let html, _) = block {
				let visible = AuthoredHTML.nodes(html).filter { $0.tag != "style" && !($0.tag == "#text" && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
				if visible.isEmpty { continue }
				return visible.first?.tag == "h1" ? index + 1 : 0
			}
			return 0
		}
		return 0
	}

	static func hasOpeningTitle(_ blocks: [ExportBlock]) -> Bool { openingTitleBlockCount(blocks) > 0 }

	static func html(_ headings: [ExportHeading], indent: String = "") -> String {
		guard !headings.isEmpty else { return "" }
		let title = MarkdownRenderer.escape(String(localized: "Table of Contents"))
		let inner = indent + "\t"
		var lines = [
			indent + "<details>",
			inner + "<summary>\(title)</summary>",
			inner + "<h2>\(title)</h2>"
		]
		func list(_ nodes: [Node], indent: String) {
			lines.append(indent + "<ul>")
			let item = indent + "\t"
			for node in nodes {
				let text = MarkdownRenderer.escape(node.heading.content.plainText)
				let link = "<a href=\"#\(node.heading.identifier)\">\(text)</a>"
				if node.children.isEmpty {
					lines.append(item + "<li>\(link)</li>")
				} else {
					lines.append(item + "<li>")
					lines.append(item + "\t" + link)
					list(node.children, indent: item + "\t")
					lines.append(item + "</li>")
				}
			}
			lines.append(indent + "</ul>")
		}
		list(tree(headings), indent: inner)
		lines.append(indent + "</details>")
		return lines.joined(separator: "\n")
	}

	static func list(_ headings: [ExportHeading], pages: [String: Int]) -> ExportBlock {
		func items(_ nodes: [Node]) -> ExportList {
			ExportList(isOrdered: false, items: nodes.map { node in
				let heading = node.heading
				let label = heading.content.plainText + ", page " + String(pages[heading.identifier] ?? 1)
				return ExportListItem(content: [.link(destination: "#" + heading.identifier, content: [.text(label)])],
										children: node.children.isEmpty ? [] : [.list(items(node.children))])
			})
		}
		return .list(items(tree(headings)))
	}
}
