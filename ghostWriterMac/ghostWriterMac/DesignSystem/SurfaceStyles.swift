import SwiftUI

extension View {
    func ghostList(_ title: LocalizedStringKey) -> some View {
        scrollContentBackground(.hidden)
            .background(GhostPalette.panel)
            .accessibilityLabel(Text(title))
    }

    func ghostPage() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GhostPalette.page)
    }
}
