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
