import Foundation
import CoreText

nonisolated enum PresentationText: String, CaseIterable, Codable, Sendable {
	case title = "Presentation Title"
	case heading = "Slide Titles"
	case body = "Body Text"
	case code = "Code"
	case table = "Tables"
	case notes = "Speaker Notes"

	var size: Int {
		switch self {
		case .title: 54
		case .heading: 40
		case .body: 24
		case .code: 20
		case .table: 22
		case .notes: 12
		}
	}
}

nonisolated enum PresentationColor: String, CaseIterable, Codable, Sendable {
	case background = "Slide Background"
	case title = "Presentation Title"
	case heading = "Slide Titles"
	case body = "Body Text"
	case secondary = "Secondary Text"
	case accent = "Accent"
	case link = "Hyperlinks"
	case code = "Code Text"
	case codeBackground = "Code Background"
	case header = "Table Header Text"
	case headerBackground = "Table Header Background"
	case border = "Table Borders"

	static func normalized(_ input: String) -> String? {
		let value = input.hasPrefix("#") ? String(input.dropFirst()) : input
		guard value.utf8.count == 6, value.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
		return value.uppercased()
	}
}

nonisolated enum SlideAlignment: String, CaseIterable, Codable, Sendable {
	case left = "Left", center = "Center", right = "Right"

	var xml: String {
		switch self {
		case .left: "l"
		case .center: "ctr"
		case .right: "r"
		}
	}
}

nonisolated struct PresentationType: Equatable, Codable, Sendable {
	var family: String
	var fallback: PresentationFontFallback? = nil
	var size: Int
	var bold: Bool
	var italic = false
	var alignment = SlideAlignment.left
	var linePercent = 100

	static func font(_ family: String, size: CGFloat, bold: Bool, italic: Bool) -> CTFont? {
		let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family] as CFDictionary)
		let base = CTFontCreateWithFontDescriptor(descriptor, size, nil)
		var traits: CTFontSymbolicTraits = []
		if bold { traits.insert(.traitBold) }
		if italic { traits.insert(.traitItalic) }
		let mask: CTFontSymbolicTraits = [.traitBold, .traitItalic]
		guard let face = CTFontCreateCopyWithSymbolicTraits(base, size, nil, traits, mask),
			(CTFontCopyFamilyName(face) as String).caseInsensitiveCompare(family) == .orderedSame,
			CTFontGetSymbolicTraits(face).intersection(mask) == traits else { return nil }
		return face
	}

	var available: Bool {
		Self.font(family, size: CGFloat(size), bold: bold, italic: italic) != nil
	}

	var minimumContrast: Double { size >= 18 || (bold && size >= 14) ? 3 : 4.5 }
}

nonisolated struct PresentationStyle: Equatable, Codable, Sendable {
	var theme: PowerPointTheme = .warmPaper
	var layout = PresentationLayout()
	private var fonts = [PresentationText: PresentationType]()
	private var colors = [PresentationColor: String]()
	var customPalette: Bool { !colors.isEmpty }

	subscript(_ role: PresentationText) -> PresentationType {
		get {
			if let custom = fonts[role] { return custom }
			let family = role == .code ? "Courier New" : fonts[.body]?.family ?? "Arial"
			return PresentationType(family: family, size: role.size, bold: role == .title || role == .heading)
		}
		set { fonts[role] = newValue }
	}

	subscript(color role: PresentationColor) -> String {
		get {
			if let hex = colors[role] { return hex }
			let palette = theme.palette
			switch role {
			case .background: return palette.background
			case .title, .heading, .accent: return palette.accent
			case .body, .code, .header: return palette.text
			case .secondary: return palette.secondaryText
			case .link: return palette.link
			case .codeBackground, .headerBackground: return palette.accentSoft
			case .border: return palette.border
			}
		}
		set {
			guard let value = PresentationColor.normalized(newValue) else { return }
			colors[role] = nil
			if value != self[color: role] { colors[role] = value }
		}
	}

	mutating func setPalette(_ theme: PowerPointTheme) {
		self.theme = theme
		colors.removeAll()
	}

	var valid: Bool {
		colors.values.allSatisfy { PresentationColor.normalized($0) != nil } &&
			fonts.values.allSatisfy {
				!$0.family.isEmpty && $0.family.utf8.count <= 512 &&
					!$0.family.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) &&
					(6...144).contains($0.size) && (100...200).contains($0.linePercent) }
	}
}
