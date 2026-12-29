import Foundation

/// Keep the original location until the writer has resolved links and images.
nonisolated struct CompilationSource: Equatable, Sendable {
	let sourceURL: URL
	let markdown: String
	let language: String
	let libraryRoot: URL

	var title: String { sourceURL.deletingPathExtension().lastPathComponent }
	var sourceDirectory: URL { sourceURL.deletingLastPathComponent() }

	func relativeResource(_ reference: String) throws -> URL {
		guard let path = ProjectResourceResolver.Reference(reference), !path.path.hasPrefix("/") else {
			throw ProjectResourceResolver.Failure.invalidReference
		}
		return try ProjectResourceResolver(document: sourceURL, folder: libraryRoot).resolve(reference)
	}
}
