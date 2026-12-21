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
		}
		print("Optional PDF and Word smart punctuation and protected inline code passed")
	}
}
