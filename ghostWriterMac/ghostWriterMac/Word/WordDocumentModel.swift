import Foundation

nonisolated struct WordDocumentModel: Equatable, Sendable {
	var blocks: [WordBlock] = []
	var footnotes: [String: [WordBlock]] = [:]
}

nonisolated enum WordBlock: Equatable, Sendable {
	case paragraph(WordParagraph)
	case table(WordTable)
}

nonisolated struct WordParagraph: Equatable, Sendable {
	var runs: [WordRun] = []
	var styleID: String?
	var headingLevel: Int?
	var list: WordListReference?
	var isBlockQuote = false
	var isCodeBlock = false
	var isThematicSeparator = false
	var pageBreakBefore = false
	var openingStyle: String?
	var sourceDirectory: URL?
	var language: String?
	var startsSourceDocument = false
}

nonisolated struct WordRun: Equatable, Sendable {
	var text = ""
	var bold = false
	var italic = false
	var underline = false
	var strikethrough = false
	var footnoteLabel: String?
	var inlineCode = false
	var hyperlink: String?
	var bookmark: String?
	var image: WordImage?
}

nonisolated struct WordImage: Equatable, Sendable {
	var fileName: String
	var data: Data? = nil
	var alternativeText: String? = nil
	var isDecorative = false
	var externalTarget: String? = nil
}

nonisolated struct WordListReference: Equatable, Sendable {
	enum Kind: Equatable, Sendable {
		case bullet
		case numbered(start: Int)
	}

	var identifier = ""
	var level: Int
	var kind: Kind
}

nonisolated struct WordTable: Equatable, Sendable {
	var rows: [WordTableRow]
}

nonisolated struct WordTableRow: Equatable, Sendable {
	var cells: [[WordBlock]]
	var isHeader = false
}

nonisolated enum WordConversionError: LocalizedError, Equatable, Sendable {
	case couldNotCreateDocument
	case invalidPackage
	case missingDocument
	case oversizedDocument
	case unsupportedEncryptedDocument
	case invalidXML(String)

	var errorDescription: String? {
		switch self {
		case .couldNotCreateDocument:
			String(localized: "Could not create the Word document. Check available space and export again.")
		case .invalidPackage, .missingDocument, .invalidXML:
			String(localized: "Could not read the Word document. Save a new .docx copy in Word and import it again.")
		case .oversizedDocument:
			String(localized: "The Word document is too large. Split it into smaller documents and import them separately.")
		case .unsupportedEncryptedDocument:
			String(localized: "Save a copy without password protection in Word and import that copy.")
		}
	}
}
