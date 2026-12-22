import Foundation

enum SmartPunctuationChecks {
	static func run() throws {
		let text = "\"Don't...\" and \u{60}don't...\u{60}"
		for enabled in [false, true] {
			let data = try MarkdownToWordConverter.convert(title: "Quotes", markdown: text, usesSmartPunctuation: enabled)
			let xml = try WordExportChecks.documentXML(data)
			try verify(xml.contains(enabled ? "“Don’t…”" : "Don't..."))
			try verify(xml.contains("don't...") && xml.contains("HTMLCode"))
			var options = DocumentExporter()
			options.format = .pdf
			options.usesSmartPunctuation = enabled
			let target = FileManager.default.temporaryDirectory.appendingPathComponent("Quotes.pdf")
			let plan = try options.prepare(source: nil, to: target, language: "en", snapshot: Data(text.utf8))
			let prose = try TaggedPDFExportChecks.text(plan.data)
			try verify(prose.contains(enabled ? "“Don’t…”" : "\"Don't...\"") && prose.contains("don't..."))
			options.format = .epub
			let book = try options.prepare(source: nil, to: target.deletingPathExtension().appendingPathExtension("epub"),
				language: "en", snapshot: Data(text.utf8))
			let chapter = try EPUBExportChecks.content(book.data)
			try verify(chapter.contains(enabled ? "“Don’t…”" : "&quot;Don&#39;t...&quot;"))
			try verify(chapter.contains("<code>don&#39;t...</code>"))
		}
		print("Optional EPUB, PDF and Word smart punctuation and protected inline code passed")
	}
}
