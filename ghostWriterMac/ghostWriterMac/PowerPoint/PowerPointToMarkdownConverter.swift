import Foundation

nonisolated enum PowerPointToMarkdownConverter {
	static func markdown(from presentation: PowerPointImportedPresentation) throws -> String {
		var sections: [String] = []
		for slide in presentation.slides {
			try Task.checkCancellation()
			let title = WordBlock.paragraph(WordParagraph(runs: slide.title, headingLevel: slide.isTitleSlide ? 1 : 2))
			sections.append(WordToMarkdownConverter.markdown(from: WordDocumentModel(blocks: [title] + slide.blocks)))
			if !slide.notes.isEmpty {
				sections.append("***")
				sections.append(WordToMarkdownConverter.markdown(from: WordDocumentModel(blocks: slide.notes)))
			}
		}
		return sections.joined(separator: "\n\n") + "\n"
	}
}
