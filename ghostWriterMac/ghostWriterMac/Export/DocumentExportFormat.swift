import UniformTypeIdentifiers

nonisolated enum DocumentExportFormat: String, CaseIterable, Sendable {
    case markdown = "md"
    case plainText = "txt"
    case html = "html"

    var label: String {
        switch self {
        case .markdown: "Markdown"
        case .plainText: String(localized: "Plain Text")
        case .html: "HTML"
        }
    }

    var contentType: UTType {
        switch self {
        case .markdown: UTType(filenameExtension: rawValue) ?? .plainText
        case .plainText: .plainText
        case .html: .html
        }
    }

    func filename(for title: String) -> String { title + "." + rawValue }
}
