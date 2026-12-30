import Foundation

nonisolated enum CompilationFileWriter {
	struct CompanionAccessRequired: Error {}

	@concurrent
	static func write(title: String, sources: [CompilationSource], to destination: URL,
					options: DocumentExporter, preservesHeadings: Bool = true,
					startsDocumentsOnNewPages: Bool = true, canWriteCompanion: Bool = true) async throws {
		try Task.checkCancellation()
		guard let first = sources.first else { throw CompilationSourceError.empty }
		guard destination.isFileURL, destination.pathExtension.lowercased() == options.format.rawValue else {
			throw DocumentExporter.Failure.write(destination.lastPathComponent)
		}
		for source in sources {
			guard source.sourceURL.resolvingSymlinksInPath() != destination.resolvingSymlinksInPath(),
				!DocumentExporter.sameFile(source.sourceURL, destination) else {
				throw DocumentExporter.Failure.sameFile
			}
		}
		let markdown = options.format == .markdown
		let html = options.format == .html
		let preparation = CompilationDocument.Options(
			preservesHeadings: [.plainText, .powerPoint, .brf].contains(options.format) || preservesHeadings,
			preservingHTML: markdown || html || options.format == .epub, usesSmartPunctuation: options.usesSmartPunctuation,
			includesImages: [.markdown, .pdf, .epub, .powerPoint, .eBraille].contains(options.format) || (html && options.localImages != .preserve),
			includesLinkedFiles: markdown || (options.format != .brf && options.includesLinkedFiles))
		let resources = try CompilationResources(title: title, destination: destination,
			copyImages: markdown || (html && options.localImages == .copy))
		defer { resources.cleanUp() }
		let data: Data
		switch options.format {
		case .brf, .eBraille:
			let document = try CompilationDocument.prepare(sources, options: preparation, resources: resources)
			let plan = try await options.brailleExport(document, title: title, language: first.language,
				source: resources.directory.appendingPathComponent("Compilation.md"), destination: destination, project: nil,
				attachmentDirectory: resources.directory)
			if let missing = plan.review.missing.sorted().first { throw DocumentExporter.Failure.unreadable(missing) }
			data = plan.data
		case .word, .pdf, .epub, .powerPoint:
			let images = ProjectExportResources(options: options,
				source: resources.directory.appendingPathComponent("Compilation.md"), destination: destination, project: nil)
			if options.format == .word {
				data = try WordCompilation.write(title: title, sources: sources, options: options,
					preservesHeadings: preservesHeadings, startsDocumentsOnNewPages: startsDocumentsOnNewPages,
					staging: resources, resources: images)
			} else {
				let document = try CompilationDocument.prepare(sources, options: preparation, resources: resources)
				if options.format == .epub {
					var style = options.epubStyle
					data = try EPUBWriter.write(title: title, document: document, resources: images,
						language: first.language, style: style.resolve(), attachmentDirectory: resources.directory)
				} else if options.format == .powerPoint {
					let deck = PowerPointWriter.Presentation(title: title, document: document,
						style: options.presentationStyle, language: first.language)
					data = try await options.presentationData(deck, resources: images)
				} else {
					data = try TaggedPDFWriter.write(title: title, document: document, resources: images,
						documentLanguage: first.language, includesTableOfContents: options.includesTableOfContents,
						startsDocumentsOnNewPages: startsDocumentsOnNewPages)
				}
			}
			if let missing = images.review.missing.sorted().first { throw DocumentExporter.Failure.unreadable(missing) }
		case .markdown, .plainText, .html:
			let document = try CompilationDocument.prepare(sources, options: preparation, resources: resources)
			try Task.checkCancellation()
			data = try CompilationTextWriter.data(document, title: title, language: first.language,
				directory: resources.directory, destination: destination, options: options)
		}
		try Task.checkCancellation()
		// A Save panel grants the chosen file alone. Request folder access only for actual copies.
		if resources.companion != nil && !canWriteCompanion { throw CompanionAccessRequired() }
		// Commit the document last. No cancellation point after the atomic replacement.
		let writer = ExportResourceWriter(destination: destination, data: data, review: .init(),
			folder: resources.companion, copies: resources.copies)
		try writer.write()
	}
}
