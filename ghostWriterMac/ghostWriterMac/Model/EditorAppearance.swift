import AppKit

enum WritingTheme: String, Codable, CaseIterable {
	case ghostWriter, parchment, forest, midnight, highContrast, custom

	var title: String {
		switch self {
		case .ghostWriter: "ghostWriter"
		case .parchment: String(localized: "Parchment")
		case .forest: String(localized: "Forest")
		case .midnight: String(localized: "Midnight")
		case .highContrast: String(localized: "High Contrast")
		case .custom: String(localized: "Custom")
		}
	}
}

enum WritingFont: String, Codable, CaseIterable {
	case monospaced, system, serif, rounded, custom

	var title: String {
		switch self {
		case .monospaced: String(localized: "System Monospaced")
		case .system: String(localized: "System")
		case .serif: String(localized: "System Serif")
		case .rounded: String(localized: "System Rounded")
		case .custom: String(localized: "Custom")
		}
	}
}

struct EditorAppearance: Codable, Equatable {
	struct Palette: Codable, Equatable {
		var theme: WritingTheme = .ghostWriter
		var custom: WritingColors?
	}

	// Older preference records have no syntax coloring key.
	private var useSyntaxColors: Bool?
	var syntaxColoring: Bool {
		get { useSyntaxColors ?? false }
		set { useSyntaxColors = newValue ? true : nil }
	}

	var light = Palette()
	var dark = Palette()
	var font: WritingFont = .monospaced
	var customFontName: String?
	var pointSize: Double?

	var baseSize: Double {
		pointSize ?? NSFont.preferredFont(forTextStyle: .body).pointSize
	}
}

struct WritingColors: Codable, Equatable {
	var text: WritingColor
	var background: WritingColor
	var insertion: WritingColor
}

// Store opaque sRGB components, independent of the display's color profile.
struct WritingColor: Codable, Equatable {
	let red: Double
	let green: Double
	let blue: Double

	init(_ color: NSColor) {
		let rgb = color.usingColorSpace(.sRGB) ?? .black
		red = rgb.redComponent
		green = rgb.greenComponent
		blue = rgb.blueComponent
	}

	var color: NSColor {
		NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
	}

	private var luminance: Double {
		func linear(_ value: Double) -> Double {
			value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
		}
		return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
	}

	func supportsSyntaxColor(_ ink: Self, theme: WritingTheme) -> Bool {
		contrast(with: ink) >= (theme == .highContrast ? 7 : 4.5)
	}

	func contrast(with other: Self) -> Double {
		let a = luminance, b = other.luminance
		return (max(a, b) + 0.05) / (min(a, b) + 0.05)
	}
}
