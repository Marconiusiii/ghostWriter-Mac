import Foundation

// The conversion result contains no destination paths. Placement happens only
// after the user has reviewed any missing or out-of-folder images.
nonisolated struct MarkdownDocumentImport: Sendable {
	let markdown: String
	private(set) var notices: [String] = []
	let resources: DocumentAssets.Collection

	init(source: URL, project: ProjectResourceResolver.Project, includeImages: Bool,
		powerPointOptions: PowerPointImportOptions = .init()) throws {
		guard let format = DocumentImportFormat(source: source) else { throw DocumentImporter.Failure.unsupported }
		try DocumentAvailability.requireLocal(source)
		if format == .pptx {
			let presentation = try PowerPointDocumentImport(source: source, project: project, options: powerPointOptions)
			markdown = presentation.markdown
			resources = presentation.resources
			notices = presentation.notices
			return
		}
		let coordinator = NSFileCoordinator()
		var error: NSError?
		var result: Result<Data, Error>?
		coordinator.coordinate(readingItemAt: source, options: [], error: &error) { url in
			result = Result {
				guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
					throw DocumentImporter.Failure.unsupported
				}
				return try BoundedFile.read(url, maximumBytes: 128 * 1024 * 1024)
			}
		}
		if let error { throw error }
		guard let result else { throw DocumentImporter.Failure.read }
		let data = try result.get()
		try Task.checkCancellation()
		if format == .docx {
			let word = try WordDocumentImport(data: data, project: project, includeImages: includeImages)
			markdown = word.markdown
			resources = word.resources
			return
		}
		// Preserve an authored UTF-8 byte order mark along with the original line endings.
		let text = String(decoding: data, as: UTF8.self)
		guard !data.contains(0), text.utf8.elementsEqual(data) else {
			throw DocumentImporter.Failure.encoding
		}
		markdown = text
		if includeImages && (text.contains("![") || text.localizedCaseInsensitiveContains("<img")) {
			resources = DocumentAssets.collect(DocumentAssets.localSources(text), project: project)
		} else {
			resources = DocumentAssets.Collection()
		}
	}

	func place(source: URL, in directory: URL, located: DocumentAssets.Images) throws -> URL {
		try Task.checkCancellation()
		let images = resources.images.merging(located) { _, replacement in replacement }
		let target = try DocumentStorage.importDestination(for: source, in: directory)
		let plan = try DocumentAssets.Plan(markdown, images: images).named(for: target)
		try Task.checkCancellation()
		try plan.install(beside: target) { text in
			try Task.checkCancellation()
			try CoordinatedFileAccess.write(target) { file in
				try Task.checkCancellation()
				try Data(text.utf8).write(to: file, options: .withoutOverwriting)
			}
		}
		return target
	}
}
