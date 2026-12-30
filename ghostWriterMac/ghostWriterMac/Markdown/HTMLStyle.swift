import Foundation

// The template receives resolved CSS, never the user's file URL.
nonisolated enum HTMLExportStyle: Equatable, Sendable {
	case ghostWriter, standard, theme(BuiltInStylesheet), custom(String), none

	// Built-in styles can be rendered without reading a user file.
	static let allCases: [Self] = [.ghostWriter, .standard] + BuiltInStylesheet.allCases.map(Self.theme) + [.none]
}

nonisolated enum HTMLExportOutput: String, CaseIterable, Identifiable, Sendable {
	case completeDocument
	case contentOnly

	var id: Self { self }
}
