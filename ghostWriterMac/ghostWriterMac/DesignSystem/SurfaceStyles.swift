import SwiftUI

extension View {
    func ghostInfoWindow(alignment: Alignment = .center) -> some View {
        padding(GhostSpace.margin)
            .frame(width: GhostSize.settings, alignment: alignment)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(GhostPalette.text)
            .background(GhostPalette.page)
    }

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
