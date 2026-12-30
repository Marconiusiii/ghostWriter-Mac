import Foundation

/// One private working directory per compilation. Only the writer closure may use it.
nonisolated final class CompilationResources {
	let directory: URL
	private let folder: String
	private var names = Set<String>()
	private var staged = [URL: String]()
	private(set) var linkedAssets = [String]()
	private let destination: URL?
	private let copyImages: Bool
	private(set) var companion: URL?
	private(set) var copies = [ExportResourceWriter.Copy]()
	private var published = [URL: String]()
	private let imageBudget = ExportImageResource.Budget()

	init(title: String, destination: URL? = nil, copyImages: Bool = false) throws {
		self.destination = destination
		self.copyImages = copyImages
		let files = FileManager.default
		directory = files.temporaryDirectory.appendingPathComponent("ghostWriter-Compilation-\(UUID())", isDirectory: true)
		try files.createDirectory(at: directory, withIntermediateDirectories: false)
		let name = title.replacingOccurrences(of: "/", with: "-")
		folder = DocumentAssetNaming.available(for: directory.appendingPathComponent(name + ".md"))
	}

	func cleanUp() { try? FileManager.default.removeItem(at: directory) }

	func stage(_ reference: String, from source: CompilationSource, image: Bool) throws -> String {
		try Task.checkCancellation()
		do {
			let url = try source.relativeResource(reference)
			if let destination {
				guard !DocumentExporter.sameFile(url, destination),
					url.resolvingSymlinksInPath() != destination.resolvingSymlinksInPath() else {
					throw DocumentExporter.Failure.sameFile
				}
				if !image && !ProjectExportResources.linkedExtensions.contains(url.pathExtension.lowercased()) {
					throw ProjectResourceResolver.Failure.invalidReference
				}
			}
			let relative: String
			if let existing = staged[url] {
				relative = existing
			} else {
				let name = DocumentAssetNaming.filename(url.lastPathComponent, used: names)
				relative = folder + "/" + name
				let target = directory.appendingPathComponent(relative)
				if names.isEmpty {
					try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
															withIntermediateDirectories: false)
				}
				try DocumentAvailability.requireLocal(url)
				var coordinationError: NSError?
				var result: Result<Void, Error>?
				NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
					result = Result {
						try Task.checkCancellation()
						try FileManager.default.copyItem(at: file, to: target)
					}
				}
				if let coordinationError { throw coordinationError }
				guard let result else { throw CocoaError(.fileReadUnknown) }
				try result.get()
				names.insert(name)
				staged[url] = relative
			}
			// References going to Finder must never point at the temporary directory.
			var path = relative
			if let destination, !["epub", "ebrl"].contains(destination.pathExtension.lowercased()), !image || copyImages {
				if let existing = published[url] {
					path = existing
				} else {
					let output = companion ?? ExportResourceWriter.availableFolder(for: destination)
					companion = output
					let file = directory.appendingPathComponent(relative)
					// Copied HTML images bypass the renderer's embedding pass. Apply
					// the same file checks and aggregate limits before publishing them.
					let contents: ExportResourceWriter.Copy.Contents
					if destination.pathExtension.lowercased() == "html",
						image || ExportImageResource.mediaType(for: file.pathExtension) != nil {
						guard let validated = ExportImageResource.readImage(file, budget: imageBudget) else {
							throw ProjectResourceResolver.Failure.unavailable
						}
						contents = .image(validated.data)
					} else {
						contents = .linked(file, nil)
					}
					path = ProjectExportResources.relativePath(folder: output, name: file.lastPathComponent)
					copies.append(.init(name: file.lastPathComponent, contents: contents))
					published[url] = path
				}
			}
			if !image, !linkedAssets.contains(path) { linkedAssets.append(path) }
			// Only links carry a query or fragment. Image readers need the exact staged filename.
			return image ? path : path + reference.drop { $0 != "?" && $0 != "#" }
		} catch is CancellationError {
			throw CancellationError()
		} catch let failure as DocumentExporter.Failure {
			throw failure
		} catch {
			let path = DocumentStorageKey.key(for: source.sourceURL, relativeTo: source.libraryRoot)
			throw Failure(reference: reference, document: path, cause: error)
		}
	}

	func finish() throws {
		guard !names.isEmpty else { return }
		let marker = directory.appendingPathComponent(folder).appendingPathComponent(DocumentAssetNaming.marker)
		try DocumentAssetNaming.record(Array(names)).write(to: marker, options: .withoutOverwriting)
	}

	struct Failure: LocalizedError {
		let reference: String
		let document: String
		let cause: Error

		var errorDescription: String? {
			String(localized: "Could not include \(reference) from \(document). Check the file location and access permissions.")
		}
	}
}
