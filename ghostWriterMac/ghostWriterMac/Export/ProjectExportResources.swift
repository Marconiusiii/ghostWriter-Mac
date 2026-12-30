import Foundation

// One export pass. Resolve authored destinations directly, without preview link tokens.
nonisolated final class ProjectExportResources: HTMLResourceResolver {
	private typealias Reference = ProjectResourceResolver.Reference
	static let linkedExtensions: Set<String> = [
		"md", "markdown", "pdf", "txt", "rtf", "html", "htm", "csv", "doc", "docx",
		"ppt", "pptx", "xls", "xlsx", "pages", "numbers", "key", "epub", "png", "jpg",
		"jpeg", "svg", "gif", "webp", "heic", "tif", "tiff", "wav", "mp3", "m4a", "mov", "mp4"
	]
	private let images: LocalImageHandling
	private let supportsSVG: Bool
	private let includeLinks: Bool
	private let project: ProjectResourceResolver.Project?
	private let directory: URL?
	private var scopes: [UUID: ProjectFolder.Access] = [:]
	private var paths: [URL: String] = [:]
	// Keep the same source bytes through all PDF pagination passes.
	private var paginationImages: [String: ExportImageResource.Resolved]?
	private var recoveredPaths: [String: String] = [:]
	private var names = Set<String>()
	private(set) var referencesDestination = false
	private(set) var review = ExportResourceWriter.Review()
	private(set) var copies: [ExportResourceWriter.Copy] = []
	private(set) lazy var folder = destination.map { ExportResourceWriter.availableFolder(for: $0) }
	private let destination: URL?

	init(options: DocumentExporter, source: URL?, destination: URL?, project: ProjectResourceResolver.Project?) {
		supportsSVG = options.format == .epub || options.format == .powerPoint
		images = options.format == .html ? options.localImages : .embed
		includeLinks = options.includesLinkedFiles
		if options.format == .pdf && options.includesTableOfContents { paginationImages = [:] }
		self.project = project
		directory = source?.deletingLastPathComponent()
		self.destination = destination
	}

	func link(_ destination: String) -> String? {
		guard let reference = Reference(destination) else { return MarkdownRenderer.safeLinkDestination(destination) }
		guard includeLinks else { return destination }
		return collect(destination, reference: reference, budget: nil)
	}

	func image(_ source: String, budget: ExportImageResource.Budget) -> String? {
		if let remote = MarkdownRenderer.safeRemoteImageSource(source) { return remote }
		guard let reference = Reference(source) else { return nil }
		if images == .preserve { return source }
		if let path = recoveredPaths[source] { return path }
		if let image = DocumentAssets.selected[source], budget.include(image.data) {
			if images == .embed { return "data:\(image.mediaType);base64,\(image.data.base64EncodedString())" }
			guard let path = try? copy(named: image.fileName, contents: .image(image.data)) else { return nil }
			recoveredPaths[source] = path
			return path
		}
		let result = collect(source, reference: reference, budget: budget)
		if result == nil { review.missingImages.insert(source) }
		return result
	}

	func unavailableImage(_ source: String) {
		guard Reference(source) != nil else { return }
		review.missing.insert(source)
		review.missingImages.insert(source)
	}

	func embeddedImage(_ source: String, budget: ExportImageResource.Budget, publication: Bool = false) -> ExportImageResource.Resolved? {
		guard let reference = Reference(source), budget.canLoad else { return nil }
		if let image = DocumentAssets.selected[source] ?? paginationImages?[source] {
			guard !publication || ExportImageResource.hasValidImageData(image.data, mediaType: image.mediaType) else { return nil }
			return budget.include(image.data) ? image : nil
		}
		var resolved: ExportImageResource.Resolved?
		_ = collect(source, reference: reference, budget: budget, publication: publication) { resolved = $0 }
		paginationImages?[source] = resolved
		return resolved
	}

	private func collect(_ source: String, reference: Reference, budget: ExportImageResource.Budget?,
						publication: Bool = false, receiveImage: ((ExportImageResource.Resolved) -> Void)? = nil) -> String? {
		do {
			let file: URL
			let access: ProjectFolder.Access?
			if let project {
				let resolved = try project.file(reference) { folder in
					if let access = scopes[folder.id] { return access }
					let access = try folder.access()
					scopes[folder.id] = access
					return access
				}
				file = resolved.url
				access = resolved.access
			} else if budget != nil, let managed = ExportImageResource.managedURL(
				source: String(source.prefix { $0 != "?" && $0 != "#" }), sourceDirectory: directory
			) {
				file = managed
				access = nil
			} else {
				throw ProjectResourceResolver.Failure.unavailable
			}

			if let destination, file == destination || DocumentExporter.sameFile(file, destination) {
				referencesDestination = true
				return nil
			}
			let ext = file.pathExtension.lowercased()
			let suffix = source.drop { $0 != "?" && $0 != "#" }
			let embedding = budget != nil && images == .embed
			let result: String
			if !embedding, let path = paths[file], budget == nil || ExportImageResource.mediaType(for: ext) != nil {
				return path + suffix
			}
			if budget != nil || ExportImageResource.mediaType(for: ext) != nil {
				if let receiveImage, let budget {
					let resolved = publication || supportsSVG ? ExportImageResource.readImage(file, budget: budget)
						: ExportImageResource.readEmbeddedImage(file, budget: budget)
					guard let image = resolved else {
						throw ProjectResourceResolver.Failure.unavailable
					}
					receiveImage(image)
					result = source
				} else if let image = ExportImageResource.readImage(file, budget: budget ?? linkedImageBudget) {
					if embedding {
						result = "data:\(image.mediaType);base64,\(image.data.base64EncodedString())"
					} else {
						result = try copy(file, contents: .image(image.data)) + suffix
					}
				} else {
					throw ProjectResourceResolver.Failure.unavailable
				}
			} else {
				guard let access, Self.linkedExtensions.contains(ext), FileManager.default.isReadableFile(atPath: file.path) else {
					throw ProjectResourceResolver.Failure.unavailable
				}
				result = try copy(file, contents: .linked(file, access)) + suffix
			}
			if let boundary = project?.websiteRoot ?? directory,
				!file.pathComponents.starts(with: boundary.resolvingSymlinksInPath().pathComponents) {
				review.outside.insert(file.path)
			}
			return result
		} catch {
			if project != nil, error is ProjectFolder.Failure || (error as? ProjectResourceResolver.Failure) == .outsideProject {
				if review.needsAccess == nil {
					review.needsAccess = reference.fileURL ? URL(fileURLWithPath: reference.path, isDirectory: false) : project?.document
				}
			}
			review.missing.insert(source)
			return nil
		}
	}

	private let linkedImageBudget = ExportImageResource.Budget()

	private func copy(_ url: URL, contents: ExportResourceWriter.Copy.Contents) throws -> String {
		let path = try copy(named: url.lastPathComponent, contents: contents)
		paths[url] = path
		return path
	}

	private func copy(named filename: String, contents: ExportResourceWriter.Copy.Contents) throws -> String {
		guard let folder else { throw DocumentExporter.Failure.clipboard }
		var name = filename.precomposedStringWithCanonicalMapping
		let stem = (name as NSString).deletingPathExtension
		var number = 2
		while !names.insert(name.lowercased()).inserted {
			name = "\(stem) \(number).\((filename as NSString).pathExtension)"
			number += 1
		}
		copies.append(.init(name: name, contents: contents))
		return Self.relativePath(folder: folder, name: name)
	}

	static func relativePath(folder: URL, name: String) -> String {
		let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
		let path = [folder.lastPathComponent, name].map {
			$0.addingPercentEncoding(withAllowedCharacters: allowed)!
		}.joined(separator: "/")
		return path
	}
}
