import SwiftUI

extension View {
	func ghostSheet(_ title: String, minimumWidth: CGFloat = GhostSize.settings) -> some View {
		padding(GhostSpace.margin)
			.frame(minWidth: minimumWidth)
			.foregroundStyle(GhostPalette.text)
			.background(GhostPalette.page)
			.navigationTitle(title)
			.tint(GhostPalette.accent)
	}
}
