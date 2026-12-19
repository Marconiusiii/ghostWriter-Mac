import Foundation
import Observation

// A website root describes a path convention. It never grants file access.
@MainActor @Observable final class WebsiteRootStore {
	private static let key = "websiteRootPaths"
	private let defaults: UserDefaults
	private var paths: [String]

	init(defaults: UserDefaults) {
		self.defaults = defaults
		paths = defaults.stringArray(forKey: Self.key) ?? []
	}

	func root(for document: URL?) -> URL? {
		guard let directory = document?.deletingLastPathComponent().pathComponents else { return nil }
		return paths.lazy.map { URL(fileURLWithPath: $0, isDirectory: true) }
			.filter { directory.starts(with: $0.pathComponents) }
			.max { $0.pathComponents.count < $1.pathComponents.count }
	}

	func set(_ folder: URL, for document: URL) throws {
		let root = folder.resolvingSymlinksInPath().standardizedFileURL
		guard folder.isFileURL, document.isFileURL,
				try root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true,
				document.resolvingSymlinksInPath().deletingLastPathComponent().pathComponents.starts(with: root.pathComponents)
		else { throw ProjectFolder.Failure.unrelated }
		// Choosing a parent replaces narrower roots on this document's branch only.
		let directory = document.resolvingSymlinksInPath().deletingLastPathComponent().pathComponents
		paths.removeAll { path in
			let parts = (path as NSString).pathComponents
			return parts.count > root.pathComponents.count && directory.starts(with: parts)
		}
		if !paths.contains(root.path) { paths.append(root.path) }
		defaults.set(paths, forKey: Self.key)
	}
}
