import Foundation

nonisolated enum CompilationTextWriter {
	static func data(_ document: ExportDocument, title: String, language: String, directory: URL,
					destination: URL, options: DocumentExporter) throws -> Data {
		let text: String
		switch options.format {
		case .markdown:
			text = CompilationMarkdownWriter.write(document)
		case .plainText:
			text = PlainTextWriter.write(title: title, markdown: "", preparedDocument: document,
										thematicSeparator: options.separator)
		case .html:
			var style = options.style
			let css: HTMLExportStyle = options.output == .contentOnly ? .none : try style.resolve()
			// The assembly pass already assigned final paths to copies. Only embedded
			// images still need to resolve against the temporary working directory.
			var rendering = options
			rendering.includesLinkedFiles = false
			if rendering.localImages == .copy { rendering.localImages = .preserve }
			let resources = ProjectExportResources(options: rendering, source: directory.appendingPathComponent("Compilation.md"),
												destination: destination, project: nil)
			let body = try MarkdownRenderer.compilationHTML(document, resources: resources,
				output: options.output, includesTableOfContents: options.includesTableOfContents)
			if let missing = resources.review.missing.sorted().first {
				throw DocumentExporter.Failure.unreadable(missing)
			}
			text = HTMLTemplate.exportDocument(title: title, language: language, style: css, output: options.output, body: body)
		default:
			throw DocumentExporter.Failure.write(destination.lastPathComponent)
		}
		return Data(text.utf8)
	}
}
