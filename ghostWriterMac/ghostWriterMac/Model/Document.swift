import Foundation

struct Document: Identifiable, Hashable {
	nonisolated static let libraryExtensions: Set<String> = ["md", "markdown", "mdown", "txt"]

	nonisolated static func isLibraryFile(_ url: URL) -> Bool {
		libraryExtensions.contains(url.pathExtension.lowercased())
	}

	let url: URL
	var created: Date?
	var modified: Date?
	var byteCount: Int64?
	var sync: DocumentSyncStatus = .available
	var remoteOnly = false
	var id: URL { url }
	var title: String { url.deletingPathExtension().lastPathComponent }
}

extension Document {
	static func nameOrder(_ urls: [URL]) -> [URL] {
		urls.map { (url: $0, title: $0.libraryTitle) }
			.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
			.map(\.url)
	}

	static let resourceKeys: Set<URLResourceKey> = [.creationDateKey, .contentModificationDateKey, .fileSizeKey]

	static func readMetadata(_ url: URL, cloud: Document? = nil) -> Document {
		let values = try? url.resourceValues(forKeys: resourceKeys)
		return Document(url: url,
						created: values?.creationDate ?? cloud?.created,
						modified: values?.contentModificationDate ?? cloud?.modified,
						byteCount: values?.fileSize.map(Int64.init) ?? cloud?.byteCount,
						sync: cloud?.sync ?? .available)
	}
}

extension URL {
	var libraryTitle: String {
		hasDirectoryPath ? lastPathComponent : Document(url: self).title
	}

	func replacingAncestor(_ old: URL, with new: URL) -> URL {
		guard pathComponents.starts(with: old.pathComponents) else { return self }
		let tail = pathComponents.dropFirst(old.pathComponents.count)
		return tail.isEmpty ? new : new.appendingPathComponent(tail.joined(separator: "/"), isDirectory: hasDirectoryPath)
	}
}

// Build the visual details and spoken segments from the same enabled fields.
// No field is a separate accessibility target.
struct DocumentRowPresentation {
	let title: String
	let pinned: Bool
	let detail: String
	let accessibilityLabel: String

	init(document: Document, details: DocumentDetails, folder: String?, fields: Set<FileListField>) {
		title = document.title
		pinned = fields.contains(.pinned) && details.pinned
		var spoken = pinned ? [String(localized: "Pinned"), title] : [title]
		var visible: [String] = []

		func append(_ text: String, spoken description: String? = nil) {
			visible.append(text)
			spoken.append(description ?? text)
		}

		if fields.contains(.modified), let date = document.modified {
			append(String(localized: "Modified \(DateFormatting.short(date))"), spoken: String(localized: "modified \(DateFormatting.spoken(date))"))
		}
		if fields.contains(.creation), let date = document.created {
			append(String(localized: "Created \(DateFormatting.short(date))"), spoken: String(localized: "created \(DateFormatting.spoken(date))"))
		}
		if fields.contains(.compilation) {
			append(details.included ? String(localized: "Included in Compilations") : String(localized: "Excluded from Compilations"))
		}
		if fields.contains(.size), let bytes = document.byteCount {
			append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
		}
		if fields.contains(.language) {
			append(DocumentLanguage.localizedName(for: details.language))
		}
		if fields.contains(.opened), let date = details.lastOpened {
			append(String(localized: "Last opened \(DateFormatting.short(date))"), spoken: String(localized: "last opened \(DateFormatting.spoken(date))"))
		}
		if fields.contains(.folder), let folder { append(folder) }
		if fields.contains(.cloud), let status = document.sync.statusDescription { append(status) }
		detail = visible.joined(separator: ", ")
		accessibilityLabel = spoken.joined(separator: ", ")
	}
}
