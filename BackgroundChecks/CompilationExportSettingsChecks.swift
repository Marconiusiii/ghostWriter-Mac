import Foundation
import PDFKit

enum CompilationExportSettingsChecks {
	@MainActor static func run(root: URL) async throws {
		let suite = "CompilationOptions-" + UUID().uuidString
		guard let defaults = UserDefaults(suiteName: suite) else { throw CheckFailure() }
		defer { defaults.removePersistentDomain(forName: suite) }
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let book = try storage.create("Book", in: storage.root, folder: true)
		let first = try storage.create("First", in: book, folder: false)
		let second = try storage.create("Second", in: book, folder: false)
		let skip = try storage.create("Skipped", in: book, folder: false)
		try Data("# First\n\nOpening".utf8).write(to: first)
		try Data("# Second\n\nClosing".utf8).write(to: second)
		try Data([0xff]).write(to: skip)
		let store = DocumentStore(storage: storage, defaults: defaults)
		store.metadata.toggleInclusion(skip)
		store.setLanguage("en-CA", for: second)
		var selection = try store.compilationSelection(in: book)
		_ = selection.move(second, step: .top)
		try verify(selection.includedDocuments == [second, first])
		let sources = try await store.compilationSources(for: selection)
		try verify(sources.map(\.sourceURL) == [second, first])
		let settings = AppSettings(defaults: defaults)
		settings.defaultStyle = .standard
		settings.thematicSeparator = .asterisks
		settings.usesSmartPunctuation = true
		settings.eBrailleCreator = "Ghostwriter"
		settings.eBrailleTranscriber = "Editor"
		settings.eBrailleCopyrightDate = "2025"
		_ = try await WordStylesheetLoader.choices(in: storage.root)
		settings.wordStylesheet = "Large Print.json"
		for theme in BuiltInExportTheme.allCases {
			let before = settings.wordStylesheet
			settings.wordStylesheet = theme.id
			var group = CompilationExportSettings()
			for format in [DocumentExportFormat.word, .powerPoint] {
				group.format = format
				group.prepare(settings: settings, language: "en")
				let presentation = try theme.presentation()
				let request = group.request(settings: settings, presentation: presentation)
				let target = root.appendingPathComponent(format.filename(for: theme.stem))
				try await request.write(title: "Volume", sources: sources, root: storage.root, to: target, canWriteCompanion: false)
				let part = format == .word ? "word/styles.xml" : "ppt/theme/theme1.xml"
				let xml = try WordPackage.entries(from: Data(contentsOf: target), paths: [part])
				let styles = String(decoding: xml[part] ?? Data(), as: UTF8.self)
				try verify(styles.contains(presentation[.body].family), theme.name)
				if format == .powerPoint { try verify(styles.contains(presentation[color: .heading]), theme.name) }
			}
			settings.wordStylesheet = before
		}
		var presentation = PresentationStyle()
		presentation[color: .header] = "232456"
		var session = CompilationExportSettings()
		try verify(session.format == .word)
		let supported: [DocumentExportFormat] = [.markdown, .html, .word, .pdf, .epub, .eBraille]
		try verify(DocumentExportFormat.allCases.filter(\.supportsCompilationHeadings) == supported)
		try await checkHeadingChoices(formats: supported, root: storage.root, settings: settings)
		for format in DocumentExportFormat.allCases {
			session.format = format
			session.prepare(settings: settings, language: sources[0].language)
			try verify(session.current.exporter.format == format)
			switch format {
			case .markdown:
				session.current.usesSingleHeading1 = false
			case .html:
				try verify(session.current.exporter.style == .standard)
				session.current.exporter.style = .none
				session.current.exporter.localImages = .copy
				session.current.exporter.includesTableOfContents = true
				session.current.exporter.includesLinkedFiles = true
				try verify(!session.current.exporter.copyingHTML)
				session.current.exporter.htmlDestination = .clipboard
				session.current.usesSingleHeading1 = false
				let copy = session.request(settings: settings, presentation: presentation)
				try verify(copy.preservesHeadings && !copy.mayCopyFiles && copy.options.localImages == .embed)
				let data = try await copy.clipboardHTML(title: "Collection", sources: sources)
				try verify(String(decoding: data, as: UTF8.self).components(separatedBy: "<h1 ").count == 3)
				session.current.usesSingleHeading1 = true
				session.current.exporter.htmlDestination = .file
				try verify(session.current.exporter.localImages == .copy && session.current.exporter.includesLinkedFiles)
			case .word:
				session.current.startsOnNewPages = false
			case .pdf:
				session.current.usesSingleHeading1 = false
			case .epub:
				session.current.exporter.epubStyle = .ghostWriter
			case .brf:
				session.current.exporter.brf.grade = .grade1
				session.current.exporter.brf.customLayout = true
				session.current.exporter.brf.customPage = .init(cellsPerLine: 24, linesPerPage: 8)
			case .eBraille:
				try verify(session.current.exporter.eBraille.creator == "Ghostwriter")
				session.current.exporter.eBraille.copyrightYear = "invalid"
				try verify(!session.current.canExport)
				session.current.exporter.eBraille.copyrightYear = "2024-02-29"
			case .plainText, .powerPoint: break
			}
		}

		// Revisit each format after Back without losing choices or leaking HTML options.
		for format in DocumentExportFormat.allCases.reversed() {
			session.format = format
			session.prepare(settings: settings, language: sources[0].language)
			let request = session.request(settings: settings, presentation: presentation)
			let options = request.options
			try verify(session.current.canExport && options.format == format)
			try verify(options.includesTableOfContents == (format == .html))
			try verify(options.includesLinkedFiles == (format == .html))
			try verify(request.startsOnNewPages == (format != .word))
			try verify(request.preservesHeadings == (!supported.contains(format) || format == .markdown || format == .pdf))
			try verify(options.usesSmartPunctuation && options.separator == .asterisks)
			let file = root.appendingPathComponent(format.filename(for: "Volume"))
			try await request.write(title: "Volume", sources: sources, root: storage.root,
				to: file, canWriteCompanion: false)
			let data = try Data(contentsOf: file)
			try verify(!data.isEmpty, format.rawValue)
			switch format {
			case .markdown, .plainText, .html:
				let text = String(decoding: data, as: UTF8.self)
				guard let start = text.range(of: "Second"), let end = text.range(of: "First") else {
					throw CheckFailure()
				}
				try verify(start.lowerBound < end.lowerBound && !text.contains("Skipped"))
				if format == .html { try verify(!text.contains("<style>") && options.localImages == .copy) }
			case .word:
				let parts = try WordPackage.entries(from: data, paths: ["word/styles.xml"])
				try verify(String(decoding: parts["word/styles.xml"] ?? Data(), as: UTF8.self).contains("Arial"))
				try verify(try !WordExportChecks.documentXML(data).contains("<w:pageBreakBefore"))
			case .powerPoint:
				let parts = try WordPackage.entries(from: data, paths: ["ppt/theme/theme1.xml"])
				try verify(String(decoding: parts["ppt/theme/theme1.xml"] ?? Data(), as: UTF8.self).contains("232456"))
			case .pdf:
				try verify(PDFDocument(data: data)?.pageCount == 2)
			case .epub:
				let parts = try EPUBExportChecks.inspect(data)
				try verify(String(decoding: parts["OEBPS/style.css"] ?? Data(), as: UTF8.self).contains("--page-background"))
			case .brf:
				try verify(options.brf.grade == .grade1 && options.brf.page.cellsPerLine == 24)
				try verify(data.allSatisfy { (32...95).contains($0) || [10, 12, 13].contains($0) })
			case .eBraille:
				let parts = try WordPackage.entries(from: data, paths: ["package.opf"])
				let metadata = String(decoding: parts["package.opf"] ?? Data(), as: UTF8.self)
				try verify(metadata.contains("2024-02-29") && metadata.contains("Ghostwriter"))
			}
		}
		try verify(settings.eBrailleCopyrightDate == "2025")
		try verify(selection.includedDocuments == [second, first])
		try await checkRecovery(root: storage.root, settings: settings, sources: sources)
		print("Compilation option retention, all nine saved formats, ordering, defaults and recovery passed")
	}

	private static func checkHeadingChoices(formats: [DocumentExportFormat], root: URL, settings: AppSettings) async throws {
		let chapters = ["# Chapter 1\n\n## Fruits of our labor\n\nOpening.",
			"# Chapter 2\n\n## USA\n\nText.\n\n## Expansion\n\nClosing."]
		let sources = chapters.enumerated().map { index, markdown in
			CompilationSource(sourceURL: root.appendingPathComponent("Chapter \(index + 1).md"),
				markdown: markdown, language: "en-CA", libraryRoot: root)
		}
		var session = CompilationExportSettings()
		for format in formats {
			session.format = format
			session.prepare(settings: settings, language: "en-CA")
			try verify(session.current.usesSingleHeading1)
			session.current.exporter.includesTableOfContents = format == .html
			for single in [true, false] {
				if !single { session.current.usesSingleHeading1 = false }
				let request = session.request(settings: settings, presentation: PresentationStyle())
				try verify(request.preservesHeadings == !single)
				let target = root.appendingPathComponent(format.filename(for: "Magnificent owls"))
				try await request.write(title: "Magnificent owls", sources: sources, root: root,
					to: target, canWriteCompanion: false)
				let data = try Data(contentsOf: target)
				let levels: [Int]
				switch format {
				case .markdown:
					levels = String(decoding: data, as: UTF8.self).split(separator: "\n")
						.filter { $0.first == "#" }.map { $0.prefix(while: { $0 == "#" }).count }
				case .word:
					let xml = try WordExportChecks.documentXML(data)
					levels = xml.matches(of: /<w:pStyle w:val="Heading([1-6])"/).compactMap { Int($0.1) }
				case .pdf:
					levels = try CompilationPDFExportChecks.checkSections(data, languages: sources.map(\.language))
				case .html, .epub, .eBraille:
					let body: String
					let navigation: String
					if format == .html {
						body = String(decoding: data, as: UTF8.self)
						navigation = body
					} else {
						let parts = try format == .epub ? EPUBExportChecks.inspect(data) : WordPackage.entries(from: data, withPrefix: "")
						body = String(decoding: parts[format == .epub ? "OEBPS/content.xhtml" : "content.xhtml"] ?? Data(), as: UTF8.self)
						navigation = String(decoding: parts[format == .epub ? "OEBPS/nav.xhtml" : "index.html"] ?? Data(), as: UTF8.self)
					}
					levels = body.matches(of: /<h([1-6]) id="heading-\d+"/).compactMap { Int($0.1) }
					for index in 2...5 {
						try verify(navigation.contains("#heading-\(index)\""), "\(format) missing navigation to \(index)")
					}
				default: throw CheckFailure()
				}
				try verify(levels == (single ? [1, 2, 2, 3, 3] : [1, 2, 1, 2, 2]),
					"\(format) single Heading 1 \(single) produced \(levels)")
			}
		}
		print("Single Heading 1 and original heading levels in six saved compilation formats passed")
	}

	private static func checkRecovery(root: URL, settings: AppSettings, sources: [CompilationSource]) async throws {
		var session = CompilationExportSettings()
		session.prepare(settings: settings, language: "en")
		let target = root.appendingPathComponent("Retry.docx")
		let original = Data("Existing file".utf8)
		try original.write(to: target)
		settings.wordStylesheet = "Missing.json"
		let missing = session.request(settings: settings, presentation: PresentationStyle())
		do {
			try await missing.write(title: "Retry", sources: sources, root: root, to: target, canWriteCompanion: false)
			throw CheckFailure()
		} catch is WordThemeError {}
		try verify(try Data(contentsOf: target) == original)
		settings.wordStylesheet = ""
		let retry = session.request(settings: settings, presentation: PresentationStyle())
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			try await retry.write(title: "Retry", sources: sources, root: root, to: target, canWriteCompanion: false)
		}
		do {
			try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}
		try verify(try Data(contentsOf: target) == original)
		try await retry.write(title: "Retry", sources: sources, root: root, to: target, canWriteCompanion: false)
		try verify(try WordExportChecks.documentXML(Data(contentsOf: target)).contains("Closing"))

		let illustrated = try CompilationTextExportChecks.chapters(in: root.appendingPathComponent("Pictures"))
		for format in [DocumentExportFormat.markdown, .html] {
			session.format = format
			session.prepare(settings: settings, language: "en")
			if format == .html { session.current.exporter.localImages = .copy }
			let request = session.request(settings: settings, presentation: PresentationStyle())
			let destination = root.appendingPathComponent(format.filename(for: "Pictures-" + format.rawValue))
			let folder = ExportResourceWriter.availableFolder(for: destination)
			do {
				try await request.write(title: "Pictures", sources: illustrated, root: root,
					to: destination, canWriteCompanion: false)
				throw CheckFailure()
			} catch is CompilationFileWriter.CompanionAccessRequired {}
			try verify(!FileManager.default.fileExists(atPath: folder.path))
			try verify(!FileManager.default.fileExists(atPath: destination.path))
			try await request.write(title: "Pictures", sources: illustrated, root: root,
				to: destination, canWriteCompanion: true)
			try verify(FileManager.default.fileExists(atPath: folder.appendingPathComponent("cover.png").path))
		}
	}
}
