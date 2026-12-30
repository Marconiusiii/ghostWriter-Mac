import Foundation

enum CompilationResourceChecks {
	@MainActor static func run(root: URL) async throws {
		let files = FileManager.default
		let markdown = """
		![Description](cover.png "tactile")

		[Notes](notes%20file.pdf#page=2)

		<img src="cover.png" alt="Repeat">
		"""
		let sources = try ["One", "Two"].map { name in
			let folder = root.appendingPathComponent(name, isDirectory: true)
			try files.createDirectory(at: folder, withIntermediateDirectories: true)
			let file = folder.appendingPathComponent("Chapter.md")
			try Data(markdown.utf8).write(to: file)
			for resource in ["cover.png", "notes file.pdf"] {
				try Data((name + resource).utf8).write(to: folder.appendingPathComponent(resource))
			}
			return CompilationSource(sourceURL: file, markdown: markdown, language: "en", libraryRoot: root)
		}
		let (doc, inventory, bytes, temporary) = try await CompilationDocument.withPreparedDocument(
			title: "My Book", sources: sources, options: .init(preservingHTML: true)) { document, directory in
				let folder = directory.appendingPathComponent("My-Book-images")
				let names = DocumentAssetNaming.inventory(folder) ?? []
				let data = try names.map { try Data(contentsOf: folder.appendingPathComponent($0)) }
				return (document, names, Set(data), directory)
			}
		try verify(!files.fileExists(atPath: temporary.path))
		try verify(inventory == ["cover.png", "cover-2.png", "notes-file.pdf", "notes-file-2.pdf"])
		try verify(bytes == Set(["Onecover.png", "Twocover.png", "Onenotes file.pdf", "Twonotes file.pdf"].map { Data($0.utf8) }))
		try verify(doc.compilationLinkedAssets == ["My-Book-images/notes-file.pdf", "My-Book-images/notes-file-2.pdf"])
		let images = doc.imageReferences(preservingHTML: true)
		try verify(images.map(\.alternativeText) == ["Description", "Repeat", "Description", "Repeat"])
		try verify(images.filter(\.isTactile).count == 2)
		let text = CompilationMarkdownWriter.write(doc)
		for suffix in ["", "-2"] {
			try verify(text.contains("notes-file\(suffix).pdf#page=2"), text)
			try verify(text.components(separatedBy: "My-Book-images/cover\(suffix).png").count == 3, text)
		}
		let shared = CompilationSource(sourceURL: sources[1].sourceURL,
			markdown: "[Photo](../One/cover.png)\n\n![Copy](../One/cover.png?version=1)\n\n[First](../One/Chapter.md)",
			language: "en", libraryRoot: root)
		let (sharedText, sharedFiles) = try await CompilationDocument.withPreparedDocument(
			title: "Shared", sources: [sources[0], shared]) { document, directory in
				(CompilationMarkdownWriter.write(document),
					DocumentAssetNaming.inventory(directory.appendingPathComponent("Shared-images")))
			}
		try verify(sharedFiles == ["cover.png", "notes-file.pdf"])
		try verify(sharedText.contains("[Photo](<Shared-images/cover.png>)"))
		try verify(sharedText.contains("![Copy](<Shared-images/cover.png>)"))
		try verify(sharedText.contains("[First](<#document-1>)"))
		let bad = CompilationSource(sourceURL: root.appendingPathComponent("Missing.md"),
			markdown: "![Unavailable](missing.png)", language: "en", libraryRoot: root)
		do {
			_ = try await CompilationDocument.withPreparedDocument(title: "Missing", sources: [sources[0], bad]) { _, _ in
				throw CheckFailure()
			}
			throw CheckFailure()
		} catch let failure as CompilationResources.Failure {
			try verify(failure.document == "Missing.md" && failure.reference == "missing.png")
		}
		let omitted = try await CompilationDocument.withPreparedDocument(title: "Text", sources: [bad],
			options: .init(includesImages: false, includesLinkedFiles: false)) { _, directory in
				try FileManager.default.contentsOfDirectory(atPath: directory.path)
			}
		try verify(omitted.isEmpty)
		enum WriterError: Error { case failed(URL) }
		do {
			_ = try await CompilationDocument.withPreparedDocument(title: "Error", sources: sources) { _, directory in
				throw WriterError.failed(directory)
			}
			throw CheckFailure()
		} catch WriterError.failed(let directory) {
			try verify(!files.fileExists(atPath: directory.path))
		}
		let (locations, continuation) = AsyncStream<URL>.makeStream()
		let task = Task {
			try await CompilationDocument.withPreparedDocument(title: "Cancel", sources: sources) { _, directory in
				continuation.yield(directory)
				withUnsafeCurrentTask { $0?.cancel() }
				return directory
			}
		}
		do {
			_ = try await task.value
			throw CheckFailure()
		} catch is CancellationError {}
		continuation.finish()
		var iterator = locations.makeAsyncIterator()
		guard let cancelled = await iterator.next() else { throw CheckFailure() }
		try verify(!files.fileExists(atPath: cancelled.path))
		let retry = try await CompilationDocument.withPreparedDocument(title: "My Book", sources: sources,
			options: .init(preservingHTML: true)) { document, _ in document }
		try verify(retry == doc)
		for source in sources {
			try verify(try Data(contentsOf: source.sourceURL) == Data(markdown.utf8))
			try verify(try files.contentsOfDirectory(atPath: source.sourceDirectory.path).count == 3)
		}
		print("Compilation asset collisions, reuse, descriptions, missing files, cleanup and retry passed")
	}
}
