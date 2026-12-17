import SwiftUI

enum GhostType {
    static var syntax: NSFont { editor(zoom: 100) }
    static let heading = Font.headline
    static let body = Font.body
    static let documentTitle = Font.body.weight(.semibold)
    static let detail = Font.callout
    static let symbol = Font.title3.weight(.medium)

    static func editor(zoom: Int) -> NSFont {
        let base = NSFont.preferredFont(forTextStyle: .body).pointSize
        return .monospacedSystemFont(ofSize: base * CGFloat(zoom) / 100, weight: .regular)
    }
}
