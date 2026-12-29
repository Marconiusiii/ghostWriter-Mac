import SwiftUI

extension View {
	func ghostToolbarAction() -> some View {
		ghostIcon().tint(GhostPalette.accent)
	}

	func ghostToolbar() -> some View {
		toolbarBackground(GhostPalette.panel, for: .windowToolbar)
			.toolbarBackground(.visible, for: .windowToolbar)
	}
}

extension NSToolbarItem {
	func ghostAction(_ title: String, symbol: GhostToolbarSymbol, action: Selector) {
		ghostLabel(title, symbol: symbol)
		self.action = action
	}

	func ghostLabel(_ title: String, symbol: GhostToolbarSymbol) {
		label = title
		paletteLabel = title
		image = symbol.image(for: title)
	}
}

extension NSWindow {
	func labelNativeToolbar(_ label: String) {
		// NSToolbar manages items. The accessibility label belongs to the
		// toolbar element that AppKit exposes as a child of the window.
		for case let element as any NSAccessibilityProtocol in accessibilityChildren() ?? [] {
			if element.accessibilityRole() == .toolbar {
				element.setAccessibilityLabel(label)
			}
		}
	}
}
