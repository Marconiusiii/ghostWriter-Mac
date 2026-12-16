import SwiftUI

extension View {
    func ghostSheet(_ title: String) -> some View {
        padding(GhostSpace.margin)
            .frame(minWidth: GhostSize.settings)
            .foregroundStyle(GhostPalette.text)
            .background(GhostPalette.page)
            .navigationTitle(title)
            .tint(GhostPalette.accent)
    }
}
