import SwiftUI

extension View {
    func ghostSettingsPane() -> some View {
        ghostControl()
            .padding(GhostSpace.margin)
            .frame(minWidth: GhostSize.settings)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(GhostPalette.text)
            .background(GhostPalette.panel)
    }
}
