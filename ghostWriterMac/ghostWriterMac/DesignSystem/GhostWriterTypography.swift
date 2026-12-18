import SwiftUI

enum GhostType {
    static var syntax: NSFont { editor(zoom: 100) }
    static let heading = Font.headline
    static let body = Font.body
    static let documentTitle = Font.body.weight(.semibold)
    static let detail = Font.callout
    static let symbol = Font.title3.weight(.medium)

    static func editor(zoom: Int, appearance: EditorAppearance = EditorAppearance()) -> NSFont {
        let size = appearance.baseSize * CGFloat(zoom) / 100
        switch appearance.font {
        case .monospaced: break
        case .system: return .systemFont(ofSize: size)
        case .serif, .rounded:
            let system = NSFont.systemFont(ofSize: size)
            let design: NSFontDescriptor.SystemDesign = appearance.font == .serif ? .serif : .rounded
            if let descriptor = system.fontDescriptor.withDesign(design),
               let font = NSFont(descriptor: descriptor, size: size) { return font }
            return system
        case .custom:
            if let name = appearance.customFontName, let font = NSFont(name: name, size: size) {
                return font
            }
        }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }
}
