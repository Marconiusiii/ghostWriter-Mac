import Foundation
import Observation

// Relative keys match the Library's document identities. Keep this Mac's
// per-document preferences separate from the author's Markdown source.
struct DocumentDetails: Codable, Equatable {
    var pinned = false
    var included = true
    var language = DocumentLanguage.automatic
    var lastOpened: Date?

    var pinAction: String { pinned ? "Unpin" : "Pin" }
    var compilationAction: String { included ? "Exclude from Compilations" : "Include in Compilations" }
}

@Observable final class DocumentLibraryMetadataStore {
    private let root: URL
    private let defaults: UserDefaults
    private let lastKey: String
    private let detailsKey: String
    private var records: [String: DocumentDetails] {
        didSet {
            if let data = try? PropertyListEncoder().encode(records) {
                defaults.set(data, forKey: detailsKey)
            }
        }
    }

    init(root: URL, defaults: UserDefaults, lastKey: String = "lastLocalDocument") {
        self.root = root
        self.defaults = defaults
        self.lastKey = lastKey
        let key = lastKey + ".details"
        detailsKey = key
        records = defaults.data(forKey: key).flatMap {
            try? PropertyListDecoder().decode([String: DocumentDetails].self, from: $0)
        } ?? [:]
    }

    private func key(_ url: URL) -> String {
        DocumentStorageKey.key(for: url, relativeTo: root)
    }

    var lastDocument: URL? {
        get {
            guard let path = defaults.string(forKey: lastKey) else { return nil }
            return root.appendingPathComponent(path, isDirectory: false)
        }
        set { defaults.set(newValue.map(key), forKey: lastKey) }
    }

    func details(for url: URL) -> DocumentDetails {
        records[key(url)] ?? DocumentDetails()
    }

    func togglePin(_ url: URL) {
        records[key(url), default: DocumentDetails()].pinned.toggle()
    }

    func toggleInclusion(_ url: URL) {
        records[key(url), default: DocumentDetails()].included.toggle()
    }

    func recordOpened(_ url: URL, at date: Date = .now) {
        records[key(url), default: DocumentDetails()].lastOpened = date
    }

    func relocateTree(_ url: URL, to destination: URL?, copying: Bool = false) {
        let old = key(url)
        let new = destination.map(key)
        var next = records
        for (path, details) in records where path == old || path.hasPrefix(old + "/") {
            if !copying { next.removeValue(forKey: path) }
            if let new {
                var destinationDetails = details
                if copying { destinationDetails.lastOpened = nil }
                next[new + path.dropFirst(old.count)] = destinationDetails
            }
        }
        if next != records { records = next }
    }

    func copyDetails(from other: DocumentLibraryMetadataStore, paths: [String], into folder: URL) {
        var next = records
        for path in paths {
            if let details = other.records[path] {
                next[key(folder.appendingPathComponent(path))] = details
            }
        }
        records = next
    }
}
