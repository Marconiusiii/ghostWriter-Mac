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

	var pinAction: String { pinned ? String(localized: "Unpin") : String(localized: "Pin") }
	var compilationAction: String { included ? String(localized: "Exclude from Compilations") : String(localized: "Include in Compilations") }
}

@Observable final class DocumentLibraryMetadataStore {
	private let root: URL
	private let rootPrefix: String
	private let defaults: UserDefaults
	private let lastKey: String
	private let detailsKey: String
	private var cloudRoot: URL?
	private var attaching = false

	// A relative Library key can never begin with a slash. Namespace cloud
	// keys in memory only, retaining the existing on-disk relative keys.
	func attachCloud(_ url: URL?) {
		attaching = true
		defer { attaching = false }
		cloudRoot = url
		records = records.filter { !$0.key.hasPrefix("/") }
		sorts = sorts.filter { !$0.key.hasPrefix("/") }
		orderRevision &+= 1
		guard let url else { return }
		let cloud = DocumentLibraryMetadataStore(root: url, defaults: defaults, lastKey: "lastCloudDocument")
		var next = records
		for (key, value) in cloud.records { next["/" + key] = value }
		records = next
		var orders = sorts
		for (key, var value) in cloud.sorts {
			value.manualOrder = value.manualOrder.map { "/" + $0 }
			orders["/" + key] = value
		}
		sorts = orders
	}

	private func persist<T: Encodable>(_ values: [String: T], localKey: String, suffix: String,
		cloudValue: (T) -> T) {
		guard !attaching else { return }
		let local = values.filter { !$0.key.hasPrefix("/") }
		if let data = try? PropertyListEncoder().encode(local) { defaults.set(data, forKey: localKey) }
		guard cloudRoot != nil else { return }
		var cloud = [String: T]()
		for (key, value) in values where key.hasPrefix("/") {
			cloud[String(key.dropFirst())] = cloudValue(value)
		}
		if let data = try? PropertyListEncoder().encode(cloud) {
			defaults.set(data, forKey: "lastCloudDocument." + suffix)
		}
	}

	private(set) var orderRevision = 0
	private(set) var openedRevision = 0
	private var sorts: [String: DocumentSort] {
		didSet {
			persist(sorts, localKey: lastKey + ".sorts", suffix: "sorts") { sort in
				var order = sort
				order.manualOrder = sort.manualOrder.compactMap { $0.hasPrefix("/") ? String($0.dropFirst()) : nil }
				return order
			}
		}
	}

	// Empty key is All Documents. A dot denotes the Library root folder.
	private func sortKey(_ folder: URL?) -> String {
		guard let folder else { return "" }
		if folder.path == cloudRoot?.path { return "/." }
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
			persist(records, localKey: detailsKey, suffix: "details") { $0 }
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
		if let cloudRoot, path.hasPrefix(cloudRoot.path + "/") {
			return String(path.dropFirst(cloudRoot.path.count))
		}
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
		set {
			if let value = newValue.map(key), value.hasPrefix("/") {
				defaults.set(String(value.dropFirst()), forKey: "lastCloudDocument")
			} else {
				defaults.set(newValue.map(key), forKey: lastKey)
			}
		}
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
		if copying, let new {
			var updated = sorts
			for (path, var sort) in sorts where path == old || path.hasPrefix(old + "/") {
				sort.manualOrder = sort.manualOrder.compactMap {
					$0.hasPrefix(old + "/") ? new + $0.dropFirst(old.count) : nil
				}
				updated[new + path.dropFirst(old.count)] = sort
			}
			if updated != sorts { sorts = updated }
		}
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
