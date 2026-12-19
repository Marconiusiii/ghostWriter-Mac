import Foundation
import UniformTypeIdentifiers

// Retain the original grant even when the file has a different canonical path.
final class ExternalMarkdownDocument {
	static let type = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
	private let grant: URL?
	let url: URL
	let fromProject: Bool

	init(_ selected: URL, creating: Bool = false, fromProject: Bool = false) throws {
		self.fromProject = fromProject
		guard selected.isFileURL, ["md", "markdown"].contains(selected.pathExtension.lowercased()) else {
			throw CocoaError(.fileReadUnsupportedScheme)
		}
		// Linked files use the folder grant only for the duration of each operation.
		let access = !fromProject && selected.startAccessingSecurityScopedResource()
		do {
			let file = selected.resolvingSymlinksInPath().standardizedFileURL
			let exists = FileManager.default.fileExists(atPath: file.path)
			guard try (creating && !exists) || file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
					["md", "markdown"].contains(file.pathExtension.lowercased()) else {
				throw CocoaError(.fileReadInvalidFileName)
			}
			url = file
			grant = access ? selected : nil
		} catch {
			if access { selected.stopAccessingSecurityScopedResource() }
			throw error
		}
	}

	deinit {
		grant?.stopAccessingSecurityScopedResource()
	}
}
