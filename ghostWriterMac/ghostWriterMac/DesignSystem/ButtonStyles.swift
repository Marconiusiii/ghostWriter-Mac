import SwiftUI

extension View {
    func ghostPrimary() -> some View {
        buttonStyle(.borderedProminent)
            .ghostControl()
            .foregroundStyle(GhostPalette.onFill)
    }

    func ghostSecondary() -> some View {
        buttonStyle(.bordered).tint(GhostPalette.accent)
    }
}
