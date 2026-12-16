import SwiftUI

extension View {
    func ghostField() -> some View {
        textFieldStyle(.roundedBorder)
            .font(GhostType.body)
            .tint(GhostPalette.accent)
    }
}
