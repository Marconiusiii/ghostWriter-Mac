import UniformTypeIdentifiers

nonisolated enum DocumentExportFormat: String, CaseIterable, Sendable {
	case markdown = "md"
	case plainText = "txt"
	case html = "html"
	case word = "docx"
	case pdf = "pdf"
	case epub = "epub"
	case powerPoint = "pptx"

	var label: String {
		switch self {
		case .markdown: "Markdown"
		case .plainText: String(localized: "Plain Text")
		case .html: "HTML"
		case .word: "Microsoft Word"
		case .pdf: "PDF"
		case .epub: "EPUB"
		case .powerPoint: "Microsoft PowerPoint"
		}
	}

	var contentType: UTType {
		switch self {
		case .markdown: UTType(filenameExtension: rawValue) ?? .plainText
		case .plainText: .plainText
		case .html: .html
		case .pdf: .pdf
		case .epub, .powerPoint: UTType(filenameExtension: rawValue) ?? .data
		case .word: UTType(filenameExtension: rawValue) ?? .data
		}
	}

	func filename(for title: String) -> String { title + "." + rawValue }
}
