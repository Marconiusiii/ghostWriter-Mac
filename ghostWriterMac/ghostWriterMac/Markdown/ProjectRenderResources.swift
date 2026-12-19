import Foundation

// One instance per background render. Only the generated page and its link map
// leave the worker. WebKit never receives a filesystem base URL.
nonisolated final class ProjectRenderResources {
	typealias Reference = ProjectResourceResolver.Reference
	let project: ProjectResourceResolver.Project
	private var scopes: [UUID: ProjectFolder.Access] = [:]
	private(set) var links: [String: String] = [:]
	private(set) var needsAccess: String?
	private(set) var renewed: [UUID: ProjectFolder] = [:]

	init(document: URL, folders: [ProjectFolder], websiteRoot: URL? = nil) {
		project = .init(document: document, folders: folders, websiteRoot: websiteRoot)
	}

	func link(_ destination: String) -> String? {
		guard Reference(destination) != nil else { return MarkdownRenderer.safeLinkDestination(destination) }
		// An activation from the previous page must never pick a different link at the same position.
		let key = "ghostwriter-project://link/\(links.count)/\(destination.hashValue)"
		links[key] = destination
		return key
	}

	func image(_ source: String, budget: ExportImageResource.Budget) -> String? {
		if let remote = MarkdownRenderer.safeRemoteImageSource(source) { return remote }
		guard !Task.isCancelled, budget.canLoad, let reference = Reference(source),
				ExportImageResource.mediaType(for: (reference.filename as NSString).pathExtension) != nil
		else { return nil }
		do {
			let file = try project.file(reference) { folder in
				if let scope = scopes[folder.id] { return scope }
				let scope = try folder.access()
				scopes[folder.id] = scope
				return scope
			}
			let current = file.access.current
			if !project.folders.contains(current) { renewed[current.id] = current }
			return withExtendedLifetime(file) {
				guard let resource = ExportImageResource.readImage(file.url, budget: budget) else { return nil }
				return "data:\(resource.mediaType);base64,\(resource.data.base64EncodedString())"
			}
		} catch ProjectResourceResolver.Failure.unavailable, ProjectResourceResolver.Failure.invalidReference {
			return nil
		} catch {
			if needsAccess == nil { needsAccess = source }
			return nil
		}
	}

	func fallback(_ source: String, alt: String?, tactile: Bool = false) -> String? {
		guard let reference = Reference(source) else { return nil }
		let description = alt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		let label = description.isEmpty ? reference.filename : description
		let message = tactile ? "Tactile graphic unavailable." : "Image unavailable."
		return "<span class=\"image-fallback\">\(message) \(MarkdownRenderer.escape(label))</span>"
	}
}
