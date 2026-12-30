import Foundation

nonisolated enum CompilationFileWriter {
	@concurrent
	static func write(title: String, sources: [CompilationSource], to destination: URL,
					options: DocumentExporter, preservesHeadings: Bool = true,
					startsDocumentsOnNewPages: Bool = true) async throws {
		try Task.checkCancellation()
		guard let first = sources.first else { throw CompilationSourceError.empty }
		guard destination.isFileURL, destination.pathExtension.lowercased() == options.format.rawValue,
			[.markdown, .plainText, .html, .word, .pdf].contains(options.format) else {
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
			preservesHeadings: options.format == .plainText || preservesHeadings,
			preservingHTML: markdown || html, usesSmartPunctuation: options.usesSmartPunctuation,
			includesImages: markdown || options.format == .pdf || (html && options.localImages != .preserve),
			includesLinkedFiles: markdown || options.includesLinkedFiles)
		let resources = try CompilationResources(title: title, destination: destination,
			copyImages: markdown || (html && options.localImages == .copy))
		defer { resources.cleanUp() }
		let data: Data
		switch options.format {
		case .word, .pdf:
			let images = ProjectExportResources(options: options,
				source: resources.directory.appendingPathComponent("Compilation.md"), destination: destination, project: nil)
			if options.format == .word {
				data = try WordCompilation.write(title: title, sources: sources, options: options,
					preservesHeadings: preservesHeadings, startsDocumentsOnNewPages: startsDocumentsOnNewPages,
					staging: resources, resources: images)
			} else {
				let document = try CompilationDocument.prepare(sources, options: preparation, resources: resources)
				data = try TaggedPDFWriter.write(title: title, document: document, resources: images,
					documentLanguage: first.language, includesTableOfContents: options.includesTableOfContents,
					startsDocumentsOnNewPages: startsDocumentsOnNewPages)
			}
			if let missing = images.review.missing.sorted().first { throw DocumentExporter.Failure.unreadable(missing) }
		default:
			let document = try CompilationDocument.prepare(sources, options: preparation, resources: resources)
			try Task.checkCancellation()
			data = try CompilationTextWriter.data(document, title: title, language: first.language,
				directory: resources.directory, destination: destination, options: options)
		}
		// Commit the document last. No cancellation point after the atomic replacement.
		let writer = ExportResourceWriter(destination: destination, data: data, review: .init(),
			folder: resources.companion, copies: resources.copies)
		try writer.write()
	}
}
