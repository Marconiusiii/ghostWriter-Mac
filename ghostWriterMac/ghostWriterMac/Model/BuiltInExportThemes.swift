import Foundation

// Bundled identifiers cannot collide with a personal JSON filename or UUID.
nonisolated enum BuiltInExportTheme: String, CaseIterable, Sendable {
	case ghostWriter, evergreen, midnightLibrary, blueprint, copperLantern, nightshade, coastalFog, highContrast, largePrint

	var stem: String {
		self == .ghostWriter ? rawValue : rawValue.prefix(1).uppercased() + rawValue.dropFirst()
	}

	var id: String { "builtin:" + rawValue }

	static func find(_ id: String?) -> Self? {
		allCases.first { $0.id == id }
	}

	var name: String {
		switch self {
		case .ghostWriter: "ghostWriter"
		case .evergreen: String(localized: "Evergreen")
		case .midnightLibrary: String(localized: "Midnight Library")
		case .blueprint: String(localized: "Blueprint")
		case .copperLantern: String(localized: "Copper Lantern")
		case .nightshade: String(localized: "Nightshade")
		case .coastalFog: String(localized: "Coastal Fog")
		case .highContrast: String(localized: "High Contrast")
		case .largePrint: String(localized: "Large Print")
		}
	}

	static func personalName(_ name: String, alongside otherNames: [String] = []) -> String {
		let names = allCases.map(\.name) + otherNames
		guard names.contains(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }) else { return name }
		return String(localized: "\(name) (Custom)")
	}

	func resource(_ suffix: String) throws -> URL {
		guard let url = Bundle.main.url(forResource: stem, withExtension: suffix) else {
			throw CocoaError(.fileNoSuchFile)
		}
		return url
	}

	func wordStyle() throws -> WordExportTheme {
		try WordExportTheme.load(from: resource("json"))
	}

	func presentation() throws -> PresentationStyle {
		let data = try Data(contentsOf: resource("presentation.json"))
		return try JSONDecoder().decode(PresentationStyleFile.self, from: data).validated().style
	}
}

extension BuiltInExportTheme {
	nonisolated var wordDescription: String {
		switch self {
		case .ghostWriter: String(localized: "Helvetica Neue with dark green headings and warm black text.")
		case .evergreen: String(localized: "Avenir Next with forest green and deep teal headings.")
		case .midnightLibrary: String(localized: "Georgia with burgundy Baskerville headings and italic quotations.")
		case .blueprint: String(localized: "Helvetica Neue with navy and blue headings and wide text columns.")
		case .copperLantern: String(localized: "Palatino with copper and ochre Optima headings.")
		case .nightshade: String(localized: "Avenir Next with aubergine and raspberry Baskerville headings.")
		case .coastalFog: String(localized: "Blue-gray Helvetica Neue with teal Avenir Next headings and extra paragraph spacing.")
		case .highContrast: String(localized: "Black Verdana on white with generous line spacing.")
		case .largePrint: String(localized: "18-point Arial with extra spacing and headings up to 28 points.")
		}
	}

	nonisolated var slideDescription: String {
		switch self {
		case .ghostWriter: String(localized: "Dark green headings and blue links on cream. Helvetica Neue throughout.")
		case .evergreen: String(localized: "Avenir Next with forest green headings and teal links on warm white.")
		case .midnightLibrary: String(localized: "Gold Baskerville headings and cream Georgia text on deep navy.")
		case .blueprint: String(localized: "Navy Helvetica Neue headings and blue links on cool white.")
		case .copperLantern: String(localized: "Copper Optima headings and dark brown Palatino text on ivory.")
		case .nightshade: String(localized: "Lavender Baskerville headings and pale Avenir Next text on dark purple.")
		case .coastalFog: String(localized: "Teal Avenir Next headings and blue-gray Helvetica Neue text on pale blue.")
		case .highContrast: String(localized: "Black Verdana on white with blue links and bold table borders.")
		case .largePrint: String(localized: "30-point Arial text with 40-point navy headings on white.")
		}
	}
}
