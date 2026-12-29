import Foundation
import Observation

// Relative keys match the Library's document identities. Keep this Mac's
// per-document preferences separate from the author's Markdown source.
struct DocumentDetails: Codable, Equatable {
	var pinned = false
	var included = true
	var language = DocumentLanguage.automatic
	var lastOpened: Date?
	var style: DocumentStyle?

	var pinAction: String { pinned ? "Unpin" : "Pin" }
	var compilationAction: String { included ? "Exclude from Compilations" : "Include in Compilations" }
}

@Observable final class DocumentLibraryMetadataStore {
	private let root: URL
	private let rootPrefix: String
	private let defaults: UserDefaults
	private let lastKey: String
	private let detailsKey: String
	private(set) var orderRevision = 0
	private(set) var openedRevision = 0
	private var sorts: [String: DocumentSort] {
		didSet {
			if let data = try? PropertyListEncoder().encode(sorts) {
				defaults.set(data, forKey: lastKey + ".sorts")
			}
		}
	}

	// Empty key is All Documents. A dot denotes the Library root folder.
	private func sortKey(_ folder: URL?) -> String {
		guard let folder else { return "" }
		return folder.path == root.path ? "." : key(folder)
	}

	func sort(for folder: URL?) -> DocumentSort {
		sorts[sortKey(folder)] ?? DocumentSort()
	}

	// The Library's visible sort puts pins first. Compilations use only saved
	// sibling positions, with new files and folders in natural filename order.
	func manuallyOrdered(_ urls: [URL], in folder: URL) -> [URL] {
		let order = sort(for: folder).manualOrder
		let ranks = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
		let ranked = urls.map { (url: $0, rank: ranks[key($0)] ?? Int.max, name: $0.lastPathComponent) }
		return ranked.sorted {
			if $0.rank != $1.rank { return $0.rank < $1.rank }
			let comparison = $0.name.localizedStandardCompare($1.name)
			return comparison == .orderedSame ? $0.url.path < $1.url.path : comparison == .orderedAscending
		}.map(\.url)
	}

	func setSort(_ value: DocumentSort, for folder: URL?) {
		sorts[sortKey(folder)] = value
	}

	private var records: [String: DocumentDetails] {
		didSet {
			if let data = try? PropertyListEncoder().encode(records) {
				defaults.set(data, forKey: detailsKey)
			}
		}
	}

	init(root: URL, defaults: UserDefaults, lastKey: String = "lastLocalDocument") {
		self.root = DocumentStorageKey.normalized(root)
		rootPrefix = self.root.path + "/"
		self.defaults = defaults
		self.lastKey = lastKey
		sorts = defaults.data(forKey: lastKey + ".sorts").flatMap {
			try? PropertyListDecoder().decode([String: DocumentSort].self, from: $0)
		} ?? [:]
		let key = lastKey + ".details"
		detailsKey = key
		records = defaults.data(forKey: key).flatMap {
			try? PropertyListDecoder().decode([String: DocumentDetails].self, from: $0)
		} ?? [:]
	}

	func key(_ url: URL) -> String {
		let path = url.path
		if path.hasPrefix(rootPrefix), !path.contains("/../"), !path.contains("/./") {
			return String(path.dropFirst(rootPrefix.count))
		}
		return DocumentStorageKey.key(for: url, relativeTo: root)
	}

	var lastDocument: URL? {
		get {
			guard let path = defaults.string(forKey: lastKey) else { return nil }
			return root.appendingPathComponent(path, isDirectory: false)
		}
		set { defaults.set(newValue.map(key), forKey: lastKey) }
	}

	func details(for url: URL) -> DocumentDetails {
		details(forKey: key(url))
	}

	func details(forKey key: String) -> DocumentDetails {
		records[key] ?? DocumentDetails()
	}

	func setLanguage(_ tag: String, for url: URL) {
		records[key(url), default: DocumentDetails()].language = tag
	}

	func setStyle(_ style: DocumentStyle?, for url: URL) {
		records[key(url), default: DocumentDetails()].style = style
	}

	func togglePin(_ url: URL) {
		records[key(url), default: DocumentDetails()].pinned.toggle()
		orderRevision &+= 1
	}

	func toggleInclusion(_ url: URL) {
		records[key(url), default: DocumentDetails()].included.toggle()
	}

	func recordOpened(_ url: URL, at date: Date = .now) {
		records[key(url), default: DocumentDetails()].lastOpened = date
		openedRevision &+= 1
	}

	func relocateTree(_ url: URL, to destination: URL?, copying: Bool = false) {
		let old = key(url)
		let new = destination.map(key)
		if !copying {
			func moved(_ path: String) -> String? {
				guard path == old || path.hasPrefix(old + "/") else { return path }
				return new.map { $0 + path.dropFirst(old.count) }
			}
			var updated: [String: DocumentSort] = [:]
			for (path, var sort) in sorts {
				guard let target = moved(path) else { continue }
				sort.manualOrder = sort.manualOrder.compactMap(moved)
				updated[target] = sort
			}
			if updated != sorts { sorts = updated }
		}
		var next = records
		for (path, details) in records where path == old || path.hasPrefix(old + "/") {
			if !copying { next.removeValue(forKey: path) }
			if let new {
				var destinationDetails = details
				if copying { destinationDetails.lastOpened = nil }
				next[new + path.dropFirst(old.count)] = destinationDetails
			}
		}
		if next != records {
			records = next
			orderRevision &+= 1
		}
	}

	func copyDetails(from other: DocumentLibraryMetadataStore, paths: [String], into folder: URL) {
		var next = records
		for path in paths {
			if let details = other.records[path] {
				next[key(folder.appendingPathComponent(path))] = details
			}
		}
		records = next
		orderRevision &+= 1
	}
}
