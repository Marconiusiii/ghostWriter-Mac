import Foundation

// Only saved, locally available Markdown is read. Never request an iCloud download.
nonisolated struct DocumentSearchIndex: Sendable {
	struct Source: Sendable, Equatable {
		let url: URL
		let modified: Date?
		let size: Int64?
		let local: Bool
	}

	private struct Entry: Sendable {
		let source: Source
		let text: String
	}

	private var entries: [URL: Entry] = [:]

	@concurrent
	func search(_ query: String, in sources: [Source]) async throws -> (DocumentSearchIndex, Set<URL>) {
		var next = DocumentSearchIndex()
		var results = Set<URL>()
		for source in sources {
			try Task.checkCancellation()
			let url = source.url
			if (url.hasDirectoryPath ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent).localizedStandardContains(query) {
				results.insert(url)
			}
			guard !url.hasDirectoryPath, source.local else { continue }
			let entry: Entry
			if let cached = entries[url], cached.source == source, source.modified != nil {
				entry = cached
			} else {
				let file = URL(fileURLWithPath: url.path)
				guard let values = try? file.resourceValues(forKeys: [
					.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .isSymbolicLinkKey, .isRegularFileKey
				]), values.isRegularFile == true, values.isSymbolicLink != true,
						values.ubiquitousItemDownloadingStatus != .notDownloaded,
						values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus != nil,
						let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
				entry = Entry(source: source, text: text)
			}
			next.entries[url] = entry
			if entry.text.localizedStandardContains(query) { results.insert(url) }
		}
		return (next, results)
	}
}

struct DocumentCount: Equatable {
	let shown: Int
	let total: Int
	let filtering: Bool
	let folders: Int

	var summary: String {
		if folders > 0 {
			if filtering { return total == 1 ? String(localized: "Showing \(shown) of \(total) item") : String(localized: "Showing \(shown) of \(total) items") }
			let documents = total - folders
			let folderCount = folders == 1 ? String(localized: "1 folder") : String(localized: "\(folders) folders")
			return folderCount + (documents == 1 ? String(localized: ", 1 document") : String(localized: ", \(documents) documents"))
		}
		if filtering { return total == 1 ? String(localized: "Showing \(shown) of \(total) document") : String(localized: "Showing \(shown) of \(total) documents") }
		return total == 1 ? String(localized: "1 document") : String(localized: "\(total) documents")
	}

	var announcement: String {
		shown == 1 ? String(localized: "Showing 1 item.") : String(localized: "Showing \(shown) items.")
	}
}
