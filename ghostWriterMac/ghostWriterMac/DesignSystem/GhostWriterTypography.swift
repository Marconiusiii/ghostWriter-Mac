import SwiftUI

enum GhostType {
    static let heading = Font.headline
    static let body = Font.body
    static let detail = Font.callout
    static let symbol = Font.title3.weight(.medium)

    static func editor(zoom: Int) -> NSFont {
        let base = NSFont.preferredFont(forTextStyle: .body).pointSize
        return .monospacedSystemFont(ofSize: base * CGFloat(zoom) / 100, weight: .regular)
    }
}
