import AppKit

@MainActor
enum HTMLClipboard {
	static func copy(_ data: Data, to board: NSPasteboard = .general) throws {
		try Task.checkCancellation()
		let item = NSPasteboardItem()
		guard let html = String(data: data, encoding: .utf8), item.setString(html, forType: .string) else {
			throw DocumentExporter.Failure.clipboard
		}
		board.clearContents()
		guard board.writeObjects([item]) else { throw DocumentExporter.Failure.clipboard }
	}
}

nonisolated struct DocumentExporter: Sendable {
	var format = DocumentExportFormat.markdown
	var brf = BRFWriter.Options()
	var eBraille = EBrailleMetadata()

	mutating func setEBrailleDefaults(_ metadata: EBrailleMetadata, language: String) {
		eBraille = metadata
		eBraille.grade = BrailleGrade.suggested(for: language, englishDefault: metadata.grade)
	}

	var presentationStyle = PresentationStyle()
	var wordTheme: WordExportTheme?
	var usesSmartPunctuation = false
	var separator = ThematicSeparator.none
	var output = HTMLExportOutput.completeDocument
	var style = DocumentStyle.ghostWriter
	var epubStyle = DocumentStyle.standard
	enum HTMLDestination { case file, clipboard }
	var htmlDestination = HTMLDestination.file
	var copyingHTML: Bool { format == .html && htmlDestination == .clipboard }

	var imageChoice: LocalImageHandling?
	var localImages: LocalImageHandling {
		get {
			if let imageChoice, !copyingHTML || imageChoice != .copy { return imageChoice }
			return output == .completeDocument ? .embed : .preserve
		}
		set { imageChoice = newValue }
	}
	var linkedFileChoice = false
	var includesLinkedFiles: Bool {
		get { !copyingHTML && linkedFileChoice }
		set { linkedFileChoice = newValue }
	}
	var includesTableOfContents = false

	enum Failure: LocalizedError {
		case clipboard, accessChanged, destinationFolder(String)
		case sameFile, review, unreadable(String), invalidText(String), write(String)

		var errorDescription: String? {
			switch self {
			case .clipboard:
				String(localized: "Could not copy HTML to the clipboard. Choose Copy HTML again or select File as the destination.")
			case .accessChanged:
				String(localized: "File access or the website root changed. Export again to use the current settings.")
			case .destinationFolder(let name):
				String(localized: "Choose \(name) to save the accompanying files beside the HTML document.")
			case .review:
				String(localized: "Review the local files before exporting.")
			case .sameFile:
				String(localized: "Choose a different name or location for the exported file.")
			case .unreadable(let name):
				String(localized: "Could not read \(name). Check that the file is available and you have permission to open it.")
			case .invalidText(let name):
				String(localized: "Could not read \(name) as text. Save the document as UTF-8 and export again.")
			case .write(let name):
				String(localized: "Could not save \(name). Check available space or choose another location.")
			}
		}
	}

	func write(source: URL?, to destination: URL, language: String, snapshot: Data? = nil,
				title: String = "Untitled") throws {
		try prepare(source: source, to: destination, language: language, snapshot: snapshot, title: title).write()
	}

	func prepareExport(source: URL?, to destination: URL, language: String, snapshot: Data? = nil,
		title: String = "Untitled", project: ProjectResourceResolver.Project? = nil) async throws -> ExportResourceWriter {
		switch format {
		case .brf, .eBraille:
			try Task.checkCancellation()
			let name = source?.deletingPathExtension().lastPathComponent ?? title
			let markdown = try decoded(input(source, destination, snapshot, name), name: name)
			var document = MarkdownDocumentParser.parse(markdown)
			var exportTitle = name
			if usesSmartPunctuation {
				document.blocks = try SmartPunctuation.blocks(document.blocks)
				exportTitle = SmartPunctuation.convert([.init(text: name)])[0]
			}
			return try await brailleExport(document, title: exportTitle, language: language,
				source: source, destination: destination, project: project)
		case .powerPoint:
			return try await preparePresentation(source: source, to: destination, language: language,
				snapshot: snapshot, title: title, project: project)
		default:
			return try prepare(source: source, to: destination, language: language,
				snapshot: snapshot, title: title, project: project)
		}
	}

	func brailleExport(_ document: ExportDocument, title: String, language: String,
						source: URL?, destination: URL, project: ProjectResourceResolver.Project?,
						attachmentDirectory: URL? = nil) async throws -> ExportResourceWriter {
		if format == .eBraille {
			let resources = ProjectExportResources(options: self, source: source, destination: destination, project: project)
			let data = try await EBrailleWriter.write(title: title, markdown: "", metadata: eBraille,
				translator: LiblouisBridge.shared, resources: resources, documentLanguage: language, preparedDocument: document,
				attachmentDirectory: attachmentDirectory)
			return ExportResourceWriter(destination: destination, data: data, review: resources.review, folder: nil, copies: [])
		}
		let data = try await BRFWriter.write(markdown: "", title: title, grade: brf.grade,
			pageSetup: brf.page, outputPurpose: brf.purpose, includeBraillePageNumbers: brf.includePageNumbers,
			translator: LiblouisBridge.shared, documentLanguage: language, preparedDocument: document)
		return ExportResourceWriter(destination: destination, data: data, review: .init(), folder: nil, copies: [])
	}

	struct ClipboardHTML: Sendable {
		let data: Data
		let review: ExportResourceWriter.Review
	}

	func prepareClipboard(source: URL?, language: String, snapshot: Data? = nil, title: String = "Untitled",
						project: ProjectResourceResolver.Project? = nil) throws -> ClipboardHTML {
		guard copyingHTML else { throw Failure.clipboard }
		try Task.checkCancellation()
		let name = source?.deletingPathExtension().lastPathComponent ?? title
		let data = try input(source, nil, snapshot, name)
		let resources = ProjectExportResources(options: self, source: source, destination: nil, project: project)
		let result = try convert(data, source: source, title: name, language: language, resources: resources)
		guard resources.copies.isEmpty else { throw Failure.clipboard }
		return ClipboardHTML(data: result, review: resources.review)
	}

	func prepare(source: URL?, to destination: URL, language: String, snapshot: Data? = nil,
				title: String = "Untitled", project: ProjectResourceResolver.Project? = nil) throws -> ExportResourceWriter {
		let name = source?.deletingPathExtension().lastPathComponent ?? title
		let data = try input(source, destination, snapshot, name)
		// Braille formats require asynchronous translation. Never fall through to the HTML converter.
		guard format != .brf, format != .eBraille else { throw Failure.write(destination.lastPathComponent) }
		let resources = ProjectExportResources(options: self, source: source, destination: destination, project: project)
		let result = try convert(data, source: source, title: name, language: language, resources: resources)
		guard !resources.referencesDestination else { throw Failure.sameFile }
		return ExportResourceWriter(destination: destination, data: result, review: resources.review,
			folder: resources.copies.isEmpty ? nil : resources.folder, copies: resources.copies)
	}

	private func input(_ source: URL?, _ destination: URL?, _ snapshot: Data?, _ name: String) throws -> Data {
		if let source { return try sourceData(source, destination: destination, snapshot: snapshot) }
		guard let snapshot else { throw Failure.unreadable(name) }
		return snapshot
	}

	private func sourceData(_ source: URL, destination: URL?, snapshot: Data?) throws -> Data {
		if let destination, source.resolvingSymlinksInPath() == destination.resolvingSymlinksInPath() || Self.sameFile(source, destination) {
			throw Failure.sameFile
		}
		do {
			return try snapshot ?? CoordinatedFileAccess.read(source)
		} catch let error as DocumentAvailability {
			throw error
		} catch {
			throw Failure.unreadable(source.lastPathComponent)
		}
	}

	// Different spellings on a case-insensitive volume can name the same file.
	static func sameFile(_ source: URL, _ destination: URL) -> Bool {
		guard let target = try? destination.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
				let original = try? source.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier else {
			return false
		}
		return original.isEqual(target)
	}

	private func decoded(_ data: Data, name: String) throws -> String {
		guard var markdown = String(data: data, encoding: .utf8) else {
			throw Failure.invalidText(name)
		}
		if markdown.first == "\u{feff}" { markdown.removeFirst() }
		// The shared parser splits on LF. Keep the original bytes for Markdown copies.
		if data.contains(13) {
			markdown = markdown.replacingOccurrences(of: "\r\n", with: "\n")
				.replacingOccurrences(of: "\r", with: "\n")
		}
		return markdown
	}

	private func presentation(_ markdown: String, title: String, language: String) throws -> PowerPointWriter.Presentation {
		var document = MarkdownDocumentParser.parse(markdown)
		var name = title
		if usesSmartPunctuation {
			document.blocks = try SmartPunctuation.blocks(document.blocks)
			name = SmartPunctuation.convert([.init(text: name)])[0]
		}
		return PowerPointWriter.Presentation(title: name, document: document, style: presentationStyle,
			language: DocumentLanguage.resolvedTag(language))
	}

	private func localImages(for deck: PowerPointWriter.Presentation, resources: ProjectExportResources)
		-> [String: PowerPointImageLoader.Image] {
		var images = [String: PowerPointImageLoader.Image]()
		let budget = ExportImageResource.Budget()
		var seen = Set<String>()
		for source in deck.sources where seen.insert(source).inserted {
			if URL(string: source).map(PowerPointImageLoader.isAllowedRemoteURL) == true { continue }
			guard let image = resources.embeddedImage(source, budget: budget),
				ExportImageResource.hasValidImageData(image.data, mediaType: image.mediaType) else {
				resources.unavailableImage(source)
				continue
			}
			images[source] = .init(data: image.data, mediaType: image.mediaType)
		}
		return images
	}

	// The interactive export also resolves HTTPS images and converts validated SVGs.
	func preparePresentation(source: URL?, to destination: URL, language: String, snapshot: Data?,
		title: String, project: ProjectResourceResolver.Project?) async throws -> ExportResourceWriter {
		let name = source?.deletingPathExtension().lastPathComponent ?? title
		let data = try input(source, destination, snapshot, name)
		let deck = try presentation(decoded(data, name: name), title: name, language: language)
		let resources = ProjectExportResources(options: self, source: source, destination: destination, project: project)
		let outputData = try await presentationData(deck, resources: resources)
		return ExportResourceWriter(destination: destination, data: outputData,
			review: resources.review, folder: nil, copies: [])
	}

	func presentationData(_ deck: PowerPointWriter.Presentation, resources: ProjectExportResources) async throws -> Data {
		let local = localImages(for: deck, resources: resources)
		guard !resources.referencesDestination else { throw Failure.sameFile }
		let images = try await PowerPointImageLoader.load(sources: deck.sources, localImages: local)
		for source in local.keys where images[source] == nil { resources.unavailableImage(source) }
		return try deck.data(images: images)
	}

	private func convert(_ data: Data, source: URL?, title: String, language: String, resources: ProjectExportResources) throws -> Data {
		if format == .markdown { return data }
		let markdown = try decoded(data, name: source?.lastPathComponent ?? title)
		if format == .powerPoint {
			let deck = try presentation(markdown, title: title, language: language)
			let images = localImages(for: deck, resources: resources)
			guard !images.values.contains(where: { $0.mediaType == "image/svg+xml" }),
				!deck.sources.contains(where: { URL(string: $0).map(PowerPointImageLoader.isAllowedRemoteURL) == true })
			else { throw Failure.review }
			return try deck.data(images: images)
		}
		if format == .pdf || format == .epub {
			var document = AuthoredHTML.$resolvingResources.withValue(format == .epub) {
				MarkdownDocumentParser.parse(markdown, preservingHTML: format == .epub)
			}
			var exportTitle = title
			if usesSmartPunctuation {
				document.blocks = try SmartPunctuation.blocks(document.blocks)
				exportTitle = SmartPunctuation.convert([.init(text: title)])[0]
			}
			if format == .epub {
				var selection = epubStyle
				return try EPUBWriter.write(title: exportTitle, document: document, resources: resources,
					language: DocumentLanguage.resolvedTag(language), style: selection.resolve())
			}
			return try TaggedPDFWriter.write(title: exportTitle, document: document, resources: resources,
				documentLanguage: DocumentLanguage.resolvedTag(language), includesTableOfContents: includesTableOfContents)
		}
		if format == .word {
			return try MarkdownToWordConverter.convert(title: title, markdown: markdown, resources: resources,
				documentLanguage: DocumentLanguage.resolvedTag(language), theme: wordTheme,
				usesSmartPunctuation: usesSmartPunctuation, thematicSeparator: separator)
		}
		if format == .plainText {
			return Data(PlainTextWriter.write(title: title, markdown: markdown, thematicSeparator: separator).utf8)
		}

		// A fragment has no document head and needs no access to a CSS file.
		var selectedStyle = style
		let css: HTMLExportStyle = output == .contentOnly ? .none : try selectedStyle.resolve()
		let body = MarkdownRenderer.html(
			from: markdown, title: title, sourceDirectory: source?.deletingLastPathComponent(),
			embedLocalImages: true, includesTableOfContents: includesTableOfContents, identifiesHeadings: true,
			export: output, exportResources: resources
		)
		let html = HTMLTemplate.exportDocument(title: title, language: DocumentLanguage.resolvedTag(language),
												style: css, output: output, body: body)
		return Data(html.utf8)
	}
}
