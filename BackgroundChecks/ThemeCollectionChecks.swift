import Foundation

enum ThemeCollectionChecks {
	static let stems = ["ghostWriter", "Evergreen", "MidnightLibrary", "Blueprint", "CopperLantern",
		"Nightshade", "CoastalFog", "HighContrast", "LargePrint"]

	private static let markdown = """
	# The night watch

	Field notes from the Pacific coast

	## At the water’s edge

	At dusk the fog lifts. A pair of owls call from the cypress grove.

	- Listen for a low, steady hoot.
	- Watch the treetops against the sky.

	## Field notes

	| Place | Observation |
	| --- | --- |
	| North bluff | Two owls |
	| Tide pools | One heron |

	## After dark

	> Leave the shore as quiet as you found it.

	Record the time as `20:45` in the [field guide](https://www.nps.gov/).
	"""

	static func run() async throws {
		let root = URL(fileURLWithPath: "build/Build/Products/Debug/ghostWriter Markdown.app/Contents/Resources", isDirectory: true)
		let output = URL(fileURLWithPath: "appStore/Theme Samples", isDirectory: true)
		let save = ProcessInfo.processInfo.environment["GHOSTWRITER_THEME_SAMPLES"] == "1"
		var ids = Set<String>()
		var samples = [URL: Data]()
		let data = Data(markdown.utf8)
		for stem in stems {
			let theme = try WordStylesheetChecks.checkCollectionStyle(root.appendingPathComponent("\(stem).json"))
			guard let bodyFont = theme.body?.font else { throw CheckFailure() }
			let css = try String(contentsOf: root.appendingPathComponent("\(stem).css"), encoding: .utf8)
			try BuiltInStylesheetChecks.checkCollectionCSS(css, stem: stem)
			let body = MarkdownRenderer.html(from: markdown, export: .completeDocument)
			let html = HTMLTemplate.exportDocument(title: "The night watch", language: "en", style: .custom(css), body: body)
			for part in ["<h1", "<h2", "<ul", "<table", "<th", "<blockquote", "<code", css] {
				try verify(html.contains(part), stem + " HTML missing " + part.prefix(20))
			}
			let base = output.appendingPathComponent(stem)
			samples[base.appendingPathExtension("html")] = Data(html.utf8)
			var request = DocumentExporter()
			request.format = .word
			request.wordTheme = theme
			let document = base.appendingPathExtension("docx")
			let word = try request.prepare(source: nil, to: document, language: "en", snapshot: data, title: "The night watch")
			let xml = try WordExportChecks.documentXML(word.data)
			try verify(xml.contains("The night watch") && xml.contains("<w:tbl>") && xml.contains("w:numPr"), stem)
			let styles = try WordPackage.entries(from: word.data, paths: ["word/styles.xml"])
			try verify(String(decoding: styles["word/styles.xml"] ?? Data(), as: UTF8.self).contains(bodyFont), stem)
			samples[document] = word.data
			let slide = try PresentationStyleChecks.checkCollectionStyle(root.appendingPathComponent("\(stem).presentation.json"))
			try verify(ids.insert(slide.id).inserted && bodyFont == slide.style[.body].family, stem)
			request.format = .powerPoint
			request.presentationStyle = slide.style
			let deck = base.appendingPathExtension("pptx")
			let presentation = try await request.preparePresentation(source: nil, to: deck, language: "en",
				snapshot: data, title: "The night watch", project: nil)
			let slides = try PowerPointExportChecks.content(presentation.data)
			for part in ["The night watch", "After dark", "a:tbl", "a:buChar", "+mn-lt", "+mj-lt"] {
				try verify(slides.contains(part), stem + " slides missing " + part)
			}
			let parts = try WordPackage.entries(from: presentation.data, paths: ["ppt/theme/theme1.xml"])
			let scheme = String(decoding: parts["ppt/theme/theme1.xml"] ?? Data(), as: UTF8.self)
			for part in [slide.style[.body].family, slide.style[.heading].family, slide.style[color: .heading], slide.style[color: .background]] {
				try verify(scheme.contains(part), stem + " slide theme missing " + part)
			}
			samples[deck] = presentation.data
		}
		if save {
			try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
			for url in samples.keys { try verify(!FileManager.default.fileExists(atPath: url.path), url.path) }
			for (url, bytes) in samples { try bytes.write(to: url, options: .withoutOverwriting) }
		}
		print("Verified \(samples.count) Word, HTML and PowerPoint theme exports")
	}
}
