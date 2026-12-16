import Foundation

enum DocumentSortField: String, Codable, CaseIterable, Identifiable {
    case manual
    case name
    case created
    case modified
    case lastOpened

    var id: String { rawValue }

    var label: String {
        switch self {
        case .manual: return String(localized: "Manual")
        case .name: return String(localized: "Name")
        case .created: return String(localized: "Date Created")
        case .modified: return String(localized: "Date Modified")
        case .lastOpened: return String(localized: "Last Opened")
        }
    }
}

enum SortDirection: String, Codable, CaseIterable, Identifiable {
    case ascending
    case descending

    var id: String { rawValue }

    /// Direction labels are phrased per field, because "ascending" is opaque
    /// when spoken aloud but "oldest first" is immediately clear.
    func label(for field: DocumentSortField) -> String {
        switch (field, self) {
        case (.name, .ascending): return String(localized: "A to Z")
        case (.name, .descending): return String(localized: "Z to A")
        case (_, .ascending): return String(localized: "Oldest first")
        case (_, .descending): return String(localized: "Newest first")
        }
    }
}

struct DocumentSort: Equatable, Codable {
    var field: DocumentSortField = .modified
    var direction: SortDirection = .descending

    /// Spoken summary of the current ordering, used as the sort button's
    /// accessibility value so the state is available without opening the menu.
    var spokenDescription: String {
        field == .manual ? field.label : "\(field.label), \(direction.label(for: field))"
    }

    var manualOrder: [String] = []

    func sorted(_ files: [Document], metadata: DocumentLibraryMetadataStore) -> [URL] {
        let ranks = Dictionary(manualOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        let rows = files.map { file in
            (file: file, details: metadata.details(for: file.url),
             rank: field == .manual ? ranks[metadata.key(file.url)] ?? Int.max : 0)
        }
        return rows.sorted { lhs, rhs in
            if lhs.details.pinned != rhs.details.pinned { return lhs.details.pinned }
            let comparison: ComparisonResult
            switch field {
            case .manual:
                // Input is already name-sorted, including new unranked files.
                return lhs.rank < rhs.rank
            case .name:
                comparison = lhs.file.title.localizedStandardCompare(rhs.file.title)
            case .created:
                comparison = (lhs.file.created ?? .distantPast).compare(rhs.file.created ?? .distantPast)
            case .modified:
                comparison = (lhs.file.modified ?? .distantPast).compare(rhs.file.modified ?? .distantPast)
            case .lastOpened:
                comparison = (lhs.details.lastOpened ?? .distantPast).compare(rhs.details.lastOpened ?? .distantPast)
            }
            if comparison == .orderedSame { return false }
            return comparison == (direction == .ascending ? .orderedAscending : .orderedDescending)
        }.map { $0.file.url }
    }
}
