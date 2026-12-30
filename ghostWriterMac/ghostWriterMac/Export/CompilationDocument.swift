import Foundation

nonisolated enum CompilationDocument {
	struct Options: Sendable {
		var preservesHeadings = false
		var preservingHTML = false
		var usesSmartPunctuation = false
		var includesImages = true
		var includesLinkedFiles = true
	}

	// The opening document already sits beneath its own title. Shifting its
	// subheadings would turn a correctly nested H1, H2 into H1, H3.
	static func headingLevel(_ level: Int, documentIndex: Int, isTitle: Bool) -> Int {
		if documentIndex == 0 { return isTitle ? level : max(2, level) }
		return min(6, level + 1)
	}

	private struct Chapter {
		let document: ExportDocument
		let title: String
		let number: Int
		let headingOffset: Int
		let authoredHeadingCount: Int

		func anchor(_ fragment: String) -> String {
			if fragment.isEmpty { return "#document-\(number)" }
			if fragment.hasPrefix("heading-"), let n = Int(fragment.dropFirst(8)),
				n > 0, n <= authoredHeadingCount {
				return "#heading-\(headingOffset + n)"
			}
			return "#doc\(number)-\(fragment)"
		}
	}

	/// Writers consume the prepared files here so cancellation and errors share the same cleanup.
	@concurrent
	static func withPreparedDocument<Result: Sendable>(
		title: String, sources: [CompilationSource], options: Options = Options(),
		write: @Sendable (ExportDocument, URL) async throws -> Result
	) async throws -> Result {
		try Task.checkCancellation()
		guard !sources.isEmpty else { throw CompilationSourceError.empty }
		let resources = try CompilationResources(title: title)
		defer { resources.cleanUp() }
		let document = try prepare(sources, options: options, resources: resources)
		try Task.checkCancellation()
		let result = try await write(document, resources.directory)
		try Task.checkCancellation()
		return result
	}

	static func prepare(_ sources: [CompilationSource], options: Options,
						resources: CompilationResources) throws -> ExportDocument {
		guard !sources.isEmpty else { throw CompilationSourceError.empty }
		return try AuthoredHTML.$resolvingResources.withValue(true) {
			try assemble(sources, options: options, resources: resources)
		}
	}

	private static func assemble(_ sources: [CompilationSource], options: Options,
								resources: CompilationResources) throws -> ExportDocument {
		// Index all chapter starts before resolving forward links.
		var chapters = [Chapter]()
		var locations = [String: Int]()
		var output = ExportDocument()
		var headingCount = 0
		for (index, source) in sources.enumerated() {
			try Task.checkCancellation()
			var document = MarkdownDocumentParser.parse(source.markdown, footnoteOffset: output.footnoteCount,
				footnotePrefix: "doc\(index + 1)-", preservingHTML: options.preservingHTML)
			output.footnoteCount += document.footnoteCount
			let insertTitle = document.firstTitleHeadingIndex == nil
			if insertTitle {
				document.blocks.insert(.heading(level: 1, content: [.text(source.title)]), at: 0)
				headingCount += 1
			}
			if options.usesSmartPunctuation { document.blocks = try SmartPunctuation.blocks(document.blocks) }
			let headings = document.headings()
			let count = headings.count - (insertTitle ? 1 : 0)
			let title = headings.first { $0.level == 1 }?.content.plainText ?? source.title
			locations[source.sourceURL.standardizedFileURL.path] = index
			chapters.append(Chapter(document: document, title: title, number: index + 1,
									headingOffset: headingCount, authoredHeadingCount: count))
			headingCount += count
		}
		for (index, source) in sources.enumerated() {
			try Task.checkCancellation()
			let chapter = chapters[index]
			let start = output.blocks.count
			output.blocks += try rewrite(source, index: index, chapters: chapters, locations: locations,
										options: options, resources: resources)
			output.compilationSections.append(.init(start: start, end: output.blocks.count,
													title: chapter.title, language: source.language))
		}
		try resources.finish()
		output.compilationLinkedAssets = resources.linkedAssets
		return output
	}

	private static func rewrite(_ source: CompilationSource, index: Int, chapters: [Chapter],
								locations: [String: Int], options: Options,
								resources: CompilationResources) throws -> [ExportBlock] {
		let chapter = chapters[index]
		let preservesHeadings = options.preservesHeadings

		func destination(_ value: String, isImage: Bool) throws -> String {
			if !isImage, value.hasPrefix("#") { return chapter.anchor(String(value.dropFirst())) }
			guard let ref = ProjectResourceResolver.Reference(value), !ref.path.hasPrefix("/") else { return value }
			if !isImage {
				let file = source.sourceDirectory.appendingPathComponent(ref.path).standardizedFileURL
				if let target = locations[file.path] {
					let fragment = value.firstIndex(of: "#").map { String(value[value.index(after: $0)...]) } ?? ""
					return chapters[target].anchor(fragment)
				}
			}
			guard isImage ? options.includesImages : options.includesLinkedFiles else { return value }
			return try resources.stage(value, from: source, image: isImage)
		}

		// Scope authored identifiers and table header references to the originating chapter.
		func htmlFragment(_ html: String, keepTitle: Bool) throws -> String {
			var keep = keepTitle
			let prefix = "doc\(chapter.number)-"
			func rewriteNode(_ source: AuthoredHTML.Node) throws -> AuthoredHTML.Node {
				try Task.checkCancellation()
				var node = source
				if let id = node.attributes["id"] { node.attributes["id"] = prefix + id }
				if let headers = node.attributes["headers"] {
					node.attributes["headers"] = headers.split(whereSeparator: \.isWhitespace).map { prefix + $0 }.joined(separator: " ")
				}
				if node.tag == "a", let href = node.attributes["href"] {
					node.attributes["href"] = try destination(href, isImage: false)
				}
				if node.tag == "img", let src = node.attributes["src"] {
					node.attributes["src"] = try destination(src, isImage: true)
				}
				if !preservesHeadings, node.tag.count == 2, node.tag.first == "h", let level = Int(node.tag.dropFirst()) {
					let title = keep && level == 1
					if title { keep = false }
					node.tag = "h\(headingLevel(level, documentIndex: index, isTitle: title))"
				}
				node.children = try node.children.map(rewriteNode)
				return node
			}
			return try AuthoredHTML.nodes(html).map(rewriteNode).map(\.html).joined()
		}

		func spans(_ values: [ExportInline]) throws -> [ExportInline] {
			try values.map { value in
				try Task.checkCancellation()
				switch value {
				case .html(let html, let fallback):
					return .html(try htmlFragment(html, keepTitle: false), fallback: try spans(fallback))
				case .emphasis(let c): return .emphasis(try spans(c))
				case .strong(let c): return .strong(try spans(c))
				case .strikethrough(let c): return .strikethrough(try spans(c))
				case .underline(let c): return .underline(try spans(c))
				case .link(let target, let c): return .link(destination: try destination(target, isImage: false), content: try spans(c))
				case .image(var image): image.source = try destination(image.source, isImage: true); return .image(image)
				default: return value
				}
			}
		}
		func blocks(_ values: [ExportBlock], keepingTitleAt titleIndex: Int? = nil) throws -> [ExportBlock] {
			try values.enumerated().map { offset, value in
				try Task.checkCancellation()
				switch value {
				case .html(let html, let fallback):
					let title = offset == titleIndex
					let nestedTitle = title ? ExportDocument(blocks: fallback).firstTitleHeadingIndex : nil
					return .html(try htmlFragment(html, keepTitle: title),
								fallback: try blocks(fallback, keepingTitleAt: nestedTitle))
				case .heading(let level, let content):
					let adjusted = preservesHeadings ? level : headingLevel(level, documentIndex: index, isTitle: offset == titleIndex)
					return .heading(level: adjusted, content: try spans(content))
				case .paragraph(let content): return .paragraph(try spans(content))
				case .blockQuote(let c): return .blockQuote(try blocks(c))
				case .list(var list):
					list.items = try list.items.map { item in
						var item = item
						item.content = try spans(item.content)
						item.children = try blocks(item.children)
						return item
					}
					return .list(list)
				case .table(var table):
					table.headers = try table.headers.map(spans)
					table.rows = try table.rows.map { try $0.map(spans) }
					return .table(table)
				default: return value
				}
			}
		}
		return try blocks(chapter.document.blocks, keepingTitleAt: index == 0 ? chapter.document.firstTitleHeadingIndex : nil)
	}
}
