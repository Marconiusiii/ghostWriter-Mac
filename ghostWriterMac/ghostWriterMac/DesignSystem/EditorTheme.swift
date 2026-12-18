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
