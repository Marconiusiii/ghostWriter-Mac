import Foundation

// Persist the file reference, never the author's CSS or a sandbox path.
nonisolated enum DocumentStyle: Codable, Equatable, Sendable {
    case ghostWriter, standard, custom(CustomStylesheet), none

    enum Choice: String, CaseIterable, Sendable {
        case ghostWriter, standard, custom, none

        var label: String {
            switch self {
            case .ghostWriter: "ghostWriter"
            case .standard: String(localized: "Standard")
            case .custom: String(localized: "Custom")
            case .none: String(localized: "None")
            }
        }
    }

    var choice: Choice {
        switch self {
        case .ghostWriter: .ghostWriter
        case .standard: .standard
        case .custom: .custom
        case .none: .none
        }
    }

    // Reopen on each render/export. A moved file may need a renewed bookmark.
    mutating func resolve() throws -> HTMLExportStyle {
        switch self {
        case .ghostWriter: return .ghostWriter
        case .standard: return .standard
        case .none: return .none
        case .custom(var file):
            let css = try file.read()
            self = .custom(file)
            return .custom(css)
        }
    }
}
