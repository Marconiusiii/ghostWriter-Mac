import SwiftUI

extension View {
	func ghostSettingsPane(_ title: LocalizedStringKey) -> some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text(title).ghostHeading()
			self.ghostControl()
		}
		.padding(GhostSpace.margin)
		.frame(width: GhostSize.settingsWindow, alignment: .leading)
		.fixedSize(horizontal: false, vertical: true)
		.foregroundStyle(GhostPalette.text)
		.background(GhostPalette.panel)
	}
}
