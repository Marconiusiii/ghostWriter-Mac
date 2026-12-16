import Foundation

nonisolated enum HTMLExportStyle: String, CaseIterable, Identifiable, Sendable {
    case none
    case standard
    case ghostWriter

    var id: Self { self }

    var label: String {
        switch self {
        case .none: return String(localized: "None")
        case .standard: return String(localized: "Standard")
        case .ghostWriter: return "ghostWriter"
        }
    }
}

nonisolated enum HTMLExportOutput: String, CaseIterable, Identifiable, Sendable {
    case completeDocument
    case contentOnly

    var id: Self { self }
}
