import SwiftUI

// Named resources resolve luminosity and contrast at the point of display.
enum GhostPalette {
    static let code = Color(.codeBackground)
    static let page = Color(.pageBackground)
    static let panel = Color(.panelBackground)
    static let text = Color(.ghostText)
    static let secondary = Color(.ghostMuted)
    static let accent = Color(.ghostAccent)
    static let fill = Color(.controlFill)
    static let onFill = Color.white
    static let border = Color(.ghostBorder)
    static let link = Color(.ghostLink)
    static let editor = NSColor(resource: .editorBackground)
    static let ink = NSColor(resource: .ghostText)
    static let insertion = NSColor(resource: .ghostAccent)
}
