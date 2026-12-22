import Foundation

nonisolated struct DocumentExporter: Sendable {
	var format = DocumentExportFormat.markdown
	var wordTheme: WordExportTheme?
	var usesSmartPunctuation = false
	var separator = ThematicSeparator.none
	var output = HTMLExportOutput.completeDocument
	var style = DocumentStyle.ghostWriter
	var epubStyle = DocumentStyle.standard
	var imageChoice: LocalImageHandling?
	var localImages: LocalImageHandling {
		get { imageChoice ?? (output == .completeDocument ? .embed : .preserve) }
		set { imageChoice = newValue }
	}
	var includesLinkedFiles = false
	var includesTableOfContents = false

	enum Failure: LocalizedError {
		case accessChanged, destinationFolder(String)
		case sameFile, review, unreadable(String), invalidText(String), write(String)

		var errorDescription: String? {
			switch self {
			case .accessChanged:
				"File access or the website root changed. Export again to use the current settings."
			case .destinationFolder(let name):
				"Choose \(name) to save the accompanying files beside the HTML document."
			case .review:
				"Review the local files before exporting."
			case .sameFile:
				"Choose a different name or location for the exported file."
			case .unreadable(let name):
				"Could not read \(name). Check that the file is available and you have permission to open it."
			case .invalidText(let name):
				"Could not read \(name) as text. Save the document as UTF-8 and export again."
			case .write(let name):
				"Could not save \(name). Check available space or choose another location."
			}
		}
	}

	func write(source: URL?, to destination: URL, language: String, snapshot: Data? = nil,
				title: String = "Untitled") throws {
		try prepare(source: source, to: destination, language: language, snapshot: snapshot, title: title).write()
	}

	func prepare(source: URL?, to destination: URL, language: String, snapshot: Data? = nil,
				title: String = "Untitled", project: ProjectResourceResolver.Project? = nil) throws -> ExportResourceWriter {
		let name = source?.deletingPathExtension().lastPathComponent ?? title
		let data: Data
		if let source {
			data = try sourceData(source, destination: destination, snapshot: snapshot)
		} else if let snapshot {
			data = snapshot
		} else {
			throw Failure.unreadable(name)
		}
		let resources = ProjectExportResources(options: self, source: source, destination: destination, project: project)
		let result = try convert(data, source: source, title: name, language: language, resources: resources)
		guard !resources.referencesDestination else { throw Failure.sameFile }
		return ExportResourceWriter(destination: destination, data: result, review: resources.review,
			folder: resources.copies.isEmpty ? nil : resources.folder, copies: resources.copies)
	}

	private func sourceData(_ source: URL, destination: URL, snapshot: Data?) throws -> Data {
		guard source.resolvingSymlinksInPath() != destination.resolvingSymlinksInPath(),
				!Self.sameFile(source, destination) else {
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

	private func convert(_ data: Data, source: URL?, title: String, language: String, resources: ProjectExportResources) throws -> Data {
		if format == .markdown { return data }
		guard var markdown = String(data: data, encoding: .utf8) else {
			throw Failure.invalidText(source?.lastPathComponent ?? title)
		}
		if markdown.first == "\u{feff}" { markdown.removeFirst() }
		// The shared parser splits on LF. Keep the original bytes for Markdown copies.
		if data.contains(13) {
			markdown = markdown.replacingOccurrences(of: "\r\n", with: "\n")
				.replacingOccurrences(of: "\r", with: "\n")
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
