import Foundation
import UniformTypeIdentifiers

nonisolated enum DocumentImportFormat: String, CaseIterable, Sendable {
	case md, markdown, mdown, txt, docx, pptx

	static var contentTypes: [UTType] {
		allCases.compactMap { UTType(filenameExtension: $0.rawValue) }
	}

	init?(source: URL) {
		guard source.isFileURL else { return nil }
		self.init(rawValue: source.pathExtension.lowercased())
	}
}
