import Foundation

/// Use the Word converter directly so native list, paragraph and footnote
/// properties survive compilation without a round trip through Markdown.
nonisolated enum WordCompilation {
	private struct Chapter {
		let model: WordDocumentModel
		let titleIndex: Int
		let headingOffset: Int
		let headingCount: Int
	}

	static func write(title: String, sources: [CompilationSource], options: DocumentExporter,
					preservesHeadings: Bool, startsDocumentsOnNewPages: Bool,
					staging: CompilationResources, resources: ProjectExportResources) throws -> Data {
		guard let first = sources.first else { throw CompilationSourceError.empty }
		var theme = options.wordTheme
		if options.includesTableOfContents && theme?.tableOfContents == nil {
			if theme == nil { theme = WordExportTheme() }
			theme?.tableOfContents = WordThemeContents()
		}
		// Index native headings first, including titles inserted before forward link targets.
		var chapters = [Chapter]()
		var locations = [String: Int]()
		var total = 0
		for (index, source) in sources.enumerated() {
			try Task.checkCancellation()
			var model = try MarkdownToWordConverter.document(from: source.markdown,
				thematicSeparator: options.separator, checkCancellation: { try Task.checkCancellation() })
			model = MarkdownToWordConverter.applyingTheme(theme, to: model)
			// A separator omitted by the writer cannot carry the chapter bookmark.
			model.blocks.removeAll { block in
				guard case .paragraph(let p) = block else { return false }
				return p.isThematicSeparator && p.runs.isEmpty && !p.pageBreakBefore
			}
			let levels = model.blocks.compactMap { block -> Int? in
				if case .paragraph(let p) = block { return p.headingLevel }
				return nil
			}
			// Word needs a paragraph to carry the chapter bookmark and page break.
			if case .table? = model.blocks.first, levels.contains(1) {
				model.blocks.insert(.paragraph(WordParagraph()), at: 0)
			}
			let titleIndex: Int
			if let authored = model.blocks.firstIndex(where: isTitle) {
				titleIndex = authored
			} else {
				titleIndex = model.blocks.firstIndex { !isEmpty($0) } ?? model.blocks.count
				model.blocks.insert(.paragraph(WordParagraph(runs: [WordRun(text: source.title)], headingLevel: 1)),
									at: titleIndex)
				total += 1
			}
			if options.usesSmartPunctuation {
				model.blocks = try SmartPunctuation.wordBlocks(model.blocks)
				model.footnotes = try model.footnotes.mapValues(SmartPunctuation.wordBlocks)
			}
			locations[source.sourceURL.standardizedFileURL.path] = index
			chapters.append(Chapter(model: model, titleIndex: titleIndex, headingOffset: total, headingCount: levels.count))
			total += levels.count
		}

		var output = WordDocumentModel()
		for (index, chapter) in chapters.enumerated() {
			let source = sources[index]
			let prefix = "doc\(index + 1)-"
			func rewrite(_ run: WordRun) throws -> WordRun {
				var run = run
				if let label = run.footnoteLabel { run.footnoteLabel = prefix + label }
				if var image = run.image {
					let path = image.externalTarget ?? image.fileName
					if let ref = ProjectResourceResolver.Reference(path), !ref.path.hasPrefix("/") {
						image.externalTarget = try staging.stage(path, from: source, image: true)
						run.image = image
					}
				}
				guard let link = run.hyperlink else { return run }
				let target: Int
				if link.hasPrefix("#") {
					target = index
				} else if let ref = ProjectResourceResolver.Reference(link), !ref.path.hasPrefix("/") {
					let path = source.sourceDirectory.appendingPathComponent(ref.path).standardizedFileURL.path
					guard let other = locations[path] else {
						if options.includesLinkedFiles {
							run.hyperlink = try staging.stage(link, from: source, image: false)
						}
						return run
					}
					target = other
				} else { return run }
				if let hash = link.firstIndex(of: "#") {
					let fragment = link[link.index(after: hash)...]
					if fragment.hasPrefix("heading-"), let n = Int(fragment.dropFirst(8)),
						n > 0, n <= chapters[target].headingCount {
						run.bookmark = "GWHeading\(chapters[target].headingOffset + n)"
					}
				}
				if run.bookmark == nil { run.bookmark = "GWDocument\(target + 1)" }
				run.hyperlink = nil
				return run
			}

			func transform(_ blocks: [WordBlock], topLevel: Bool) throws -> [WordBlock] {
				try blocks.enumerated().map { offset, block in
					try Task.checkCancellation()
					switch block {
					case .paragraph(var p):
						p.runs = try p.runs.map(rewrite)
						if index > 0 || !preservesHeadings { p.openingStyle = nil }
						if !preservesHeadings, let level = p.headingLevel {
							p.headingLevel = CompilationDocument.headingLevel(level, documentIndex: index,
								isTitle: topLevel && offset == chapter.titleIndex)
						}
						if var list = p.list {
							list.identifier = prefix + list.identifier
							p.list = list
						}
						p.language = source.language
						p.startsSourceDocument = topLevel && offset == 0
						if p.startsSourceDocument && index > 0 && startsDocumentsOnNewPages { p.pageBreakBefore = true }
						return .paragraph(p)
					case .table(var table):
						for row in table.rows.indices {
							table.rows[row].cells = try table.rows[row].cells.map { try transform($0, topLevel: false) }
						}
						return .table(table)
					}
				}
			}

			if index > 0, !startsDocumentsOnNewPages, output.blocks.last.map(isEmpty) != true,
				chapter.model.blocks.first.map(isEmpty) != true {
				output.blocks.append(.paragraph(WordParagraph(language: source.language)))
			}
			output.blocks += try transform(chapter.model.blocks, topLevel: true)
			for (label, blocks) in chapter.model.footnotes {
				output.footnotes[prefix + label] = try transform(blocks, topLevel: false)
			}
		}
		try staging.finish()
		return try WordprocessingMLWriter.write(title: title, document: output, resources: resources,
												documentLanguage: first.language, theme: theme)
	}

	private static func isTitle(_ block: WordBlock) -> Bool {
		if case .paragraph(let p) = block { return p.headingLevel == 1 }
		return false
	}

	private static func isEmpty(_ block: WordBlock) -> Bool {
		guard case .paragraph(let p) = block, p.headingLevel == nil, p.list == nil,
			!p.isCodeBlock, !p.isBlockQuote, !p.isThematicSeparator else { return false }
		return p.runs.allSatisfy { $0.image == nil && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
	}
}
