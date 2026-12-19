import Foundation

nonisolated enum LocalImageHandling: String, Sendable {
	case embed, copy, preserve
}

nonisolated protocol HTMLResourceResolver: AnyObject {
	func link(_ destination: String) -> String?
	func image(_ source: String, budget: ExportImageResource.Budget) -> String?
	func fallback(_ source: String, alt: String?, tactile: Bool) -> String?
}

extension HTMLResourceResolver {
	nonisolated func fallback(_ source: String, alt: String?, tactile: Bool) -> String? {
		guard let reference = ProjectResourceResolver.Reference(source) else { return nil }
		let description = alt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		let label = description.isEmpty ? reference.filename : description
		let message = tactile ? "Tactile graphic unavailable." : "Image unavailable."
		return "<span class=\"image-fallback\">\(message) \(MarkdownRenderer.escape(label))</span>"
	}
}
