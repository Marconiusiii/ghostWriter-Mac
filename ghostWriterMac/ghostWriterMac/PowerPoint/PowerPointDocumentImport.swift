import Foundation

nonisolated struct PowerPointDocumentImport {
	let markdown: String
	let resources: DocumentAssets.Collection
	let notices: [String]

	init(source: URL, project: ProjectResourceResolver.Project, options: PowerPointImportOptions) throws {
		// Keep the archive open only inside the coordinated read. Resolve linked files afterwards.
		let coordinator = NSFileCoordinator()
		var error: NSError?
		var result: Result<PowerPointImportedPresentation, Error>?
		coordinator.coordinate(readingItemAt: source, options: [], error: &error) { url in
			result = Result {
				guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
					throw DocumentImporter.Failure.unsupported
				}
				let package = try PowerPointImportPackage(url: url)
				return try PowerPointDocumentReader(package: package, options: options,
					assetDirectory: DocumentAssets.newName()).read()
			}
		}
		if let error { throw error }
		guard let result else { throw DocumentImporter.Failure.read }
		let presentation = try result.get()
		markdown = try PowerPointToMarkdownConverter.markdown(from: presentation)
		notices = presentation.notices
		try Task.checkCancellation()
		var collection = DocumentAssets.Collection()
		if options.images {
			let links = DocumentAssets.localSources(markdown).subtracting(presentation.assets.keys)
			collection = DocumentAssets.collect(links, project: project)
			collection.images.merge(presentation.assets) { _, embedded in embedded }
		}
		resources = collection
	}
}
