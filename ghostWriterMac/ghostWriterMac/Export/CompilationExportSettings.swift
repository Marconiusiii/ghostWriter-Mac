import Foundation

/// Keep each format's choices while the user returns to the document list.
struct CompilationExportSettings {
	struct Options {
		var exporter: DocumentExporter
		var usesSingleHeading1 = true
		var startsOnNewPages = true

		var canExport: Bool {
			exporter.format != .eBraille || exporter.eBraille.validationMessage == nil
		}
	}

	var format: DocumentExportFormat = .word
	private var choices: [DocumentExportFormat: Options] = [:]

	var current: Options {
		get { choices[format] ?? Options(exporter: DocumentExporter(format: format)) }
		set { choices[format] = newValue }
	}

	mutating func prepare(settings: AppSettings, language: String) {
		guard choices[format] == nil else { return }
		var exporter = DocumentExporter(format: format)
		switch format {
		case .html: exporter.style = settings.defaultStyle
		case .brf: exporter.brf = settings.brfOptions(for: language)
		case .eBraille: exporter.setEBrailleDefaults(settings.eBrailleMetadataDefaults, language: language)
		default: break
		}
		current = Options(exporter: exporter)
	}

	/// Capture the same shared preferences as individual exports before opening the Save panel.
	func request(settings: AppSettings, presentation: PresentationStyle) -> Request {
		var options = current.exporter
		settings.refreshStyles(in: &options)
		options.separator = settings.thematicSeparator
		options.usesSmartPunctuation = settings.usesSmartPunctuation
		options.presentationStyle = presentation
		return Request(options: options, wordStylesheet: settings.wordStylesheet,
			preservesHeadings: !format.supportsCompilationHeadings || !current.usesSingleHeading1,
			startsOnNewPages: current.startsOnNewPages)
	}

	nonisolated struct Request: Sendable {
		let options: DocumentExporter
		let wordStylesheet: String
		let preservesHeadings: Bool
		let startsOnNewPages: Bool

		var mayCopyFiles: Bool {
			options.format == .markdown || (options.format == .html &&
				(options.localImages == .copy || options.includesLinkedFiles))
		}

		func clipboardHTML(title: String, sources: [CompilationSource]) async throws -> Data {
			try await CompilationFileWriter.clipboardHTML(title: title, sources: sources, options: options,
				preservesHeadings: preservesHeadings)
		}

		func write(title: String, sources: [CompilationSource], root: URL, to destination: URL,
					canWriteCompanion: Bool) async throws {
			try Task.checkCancellation()
			var resolved = options
			if resolved.format == .word && !wordStylesheet.isEmpty {
				resolved.wordTheme = try await WordStylesheetLoader.loadSelection(wordStylesheet, in: root)
			}
			try await CompilationFileWriter.write(title: title, sources: sources, to: destination,
				options: resolved, preservesHeadings: preservesHeadings, startsDocumentsOnNewPages: startsOnNewPages,
				canWriteCompanion: canWriteCompanion)
		}
	}
}
