import Foundation

import UniformTypeIdentifiers

nonisolated enum DocumentExportFormat: String, CaseIterable, Sendable {
	case markdown = "md"
	case plainText = "txt"
	case html = "html"
	case word = "docx"
	case powerPoint = "pptx"
	case pdf = "pdf"
	case epub = "epub"
	case brf = "brf"
	case eBraille = "ebrl"

	var supportsCompilationHeadings: Bool {
		switch self {
		case .markdown, .html, .word, .pdf, .epub, .eBraille: true
		case .plainText, .powerPoint, .brf: false
		}
	}

	var label: String {
		switch self {
		case .markdown: "Markdown"
		case .plainText: String(localized: "Plain Text")
		case .html: "HTML"
		case .word: "Microsoft Word"
		case .powerPoint: "Microsoft PowerPoint"
		case .pdf: "PDF"
		case .epub: "EPUB"
		case .brf: String(localized: "Braille Ready Format")
		case .eBraille: "eBraille"
		}
	}

	var contentType: UTType {
		switch self {
		case .markdown: UTType(filenameExtension: rawValue) ?? .plainText
		case .plainText: .plainText
		case .html: .html
		case .pdf: .pdf
		case .epub, .powerPoint, .brf, .eBraille: UTType(filenameExtension: rawValue) ?? .data
		case .word: UTType(filenameExtension: rawValue) ?? .data
		}
	}

	func filename(for title: String) -> String { title + "." + rawValue }
}
