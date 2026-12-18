import SwiftUI

extension View {
    func ghostField() -> some View {
        textFieldStyle(.roundedBorder)
            .font(GhostType.body)
            .tint(GhostPalette.accent)
            .overlay {
                RoundedRectangle(cornerRadius: GhostSpace.small)
                    .strokeBorder(GhostPalette.border, lineWidth: GhostSize.fieldBorder)
            }
    }
}
