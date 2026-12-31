import AppKit

struct EditorTheme {
	let text: NSColor
	let background: NSColor
	let insertion: NSColor

	static func resolve(_ palette: EditorAppearance.Palette) -> Self {
		switch palette.theme {
		case .ghostWriter: return GhostPalette.writing
		case .parchment: return GhostPalette.parchment
		case .forest: return GhostPalette.forest
		case .midnight: return GhostPalette.midnight
		case .highContrast: return GhostPalette.highContrast
		case .custom:
			guard let colors = palette.custom else { return GhostPalette.writing }
			return Self(text: colors.text.color, background: colors.background.color,
						insertion: colors.insertion.color)
		}
	}

	func syntaxColors(for theme: WritingTheme, dark: Bool, increasedContrast: Bool) -> [MarkdownSyntax.Role: NSColor] {
		let name: NSAppearance.Name = increasedContrast
			? (dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua)
			: (dark ? .darkAqua : .aqua)
		var result: [MarkdownSyntax.Role: NSColor] = [:]
		NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
			let surface = WritingColor(background)
			for (role, color) in GhostPalette.syntax {
				let ink = WritingColor(color)
				// Omit unsafe overrides so the writer’s normal text color shows through.
				if surface.supportsSyntaxColor(ink, theme: theme) {
					result[role] = ink.color
				}
			}
		}
		return result
	}

	// A user can edit the other appearance without switching the whole app.
	func snapshot(dark: Bool) -> WritingColors {
		var colors: WritingColors!
		NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
			colors = WritingColors(text: WritingColor(text), background: WritingColor(background),
									insertion: WritingColor(insertion))
		}
		return colors
	}
}
