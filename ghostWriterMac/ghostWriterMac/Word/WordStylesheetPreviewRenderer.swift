import Foundation
import QuickLookThumbnailing

nonisolated enum WordStylesheetPreviewRenderer {
	struct Selection: Equatable, Sendable {
		let root: URL
		let filename: String
		let version: WordStylesheetLoader.Version?

		init?(root: URL, filename: String?, entries: [WordStylesheetLoader.Choice]) {
			guard let filename else { return nil }
			let choice = entries.first { $0.filename == filename }
			guard filename.isEmpty || BuiltInExportTheme.find(filename) != nil || (choice?.version != nil && choice?.error == nil) else { return nil }
			self.root = root
			self.filename = filename
			version = choice?.version
		}

		var name: String {
			filename.isEmpty ? String(localized: "Standard Word output") : WordStylesheetLoader.Choice(filename: filename).name
		}
	}

	private static let sample = String(localized: """
	# After Midnight
	## A field guide to ghosts
	The old house is **quiet** until the clock strikes *twelve*.
	
	# The night watch
	## What to bring
	- A pocket watch
	- A notebook and pencil
	
	## At the door
	1. Knock twice.
	2. Listen for a reply.
	
	### A note from the guest book
	> We heard footsteps on the stairs.
	~~~swift
	let hour = 12
	~~~
	""")

	@concurrent static func document(for selection: Selection) async throws -> Data {
		try Task.checkCancellation()
		let theme = try await WordStylesheetLoader.loadSelection(selection.filename, in: selection.root)
		if let version = selection.version {
			let file = WordStylesheetLoader.directory(in: selection.root).appendingPathComponent(selection.filename)
			guard try WordStylesheetLoader.Version(file) == version else { throw LibraryError.changed }
		}
		try Task.checkCancellation()
		return try MarkdownToWordConverter.convert(title: String(localized: "After Midnight"), markdown: sample, theme: theme)
	}

	@concurrent static func render(_ selection: Selection) async throws -> CGImage {
		let data = try await document(for: selection)
		try Task.checkCancellation()
		let files = FileManager.default
		let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try files.createDirectory(at: folder, withIntermediateDirectories: false)
		defer { try? files.removeItem(at: folder) }
		let url = folder.appendingPathComponent("Preview.docx")
		try data.write(to: url, options: .withoutOverwriting)
		let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 1152, height: 1488),
			scale: 1, representationTypes: .thumbnail)
		let result = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
		try Task.checkCancellation()
		guard result.type == .thumbnail else { throw CocoaError(.fileReadUnknown) }
		return result.cgImage
	}
}
