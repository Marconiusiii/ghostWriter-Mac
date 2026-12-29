import SwiftUI

enum GhostToolbarSymbol: String {
	case newDocument = "square.and.pencil"
	case newFolder = "folder.badge.plus"
	case save = "tray.and.arrow.down"
	case outline = "list.bullet.indent"
	case insert = "plus"
	case language = "globe"
	case render = "doc.richtext"
	case export = "tray.and.arrow.up"

	func image(for title: String) -> NSImage? {
		let symbol = NSImage(systemSymbolName: rawValue, accessibilityDescription: title)
		let size = NSFont.preferredFont(forTextStyle: .title3).pointSize
		return symbol?.withSymbolConfiguration(.init(pointSize: size, weight: .medium, scale: .large)) ?? symbol
	}
}

extension View {
	func ghostIcon() -> some View {
		font(GhostType.symbol)
			.imageScale(.large)
			.frame(minWidth: GhostSize.icon, minHeight: GhostSize.icon)
	}
}
