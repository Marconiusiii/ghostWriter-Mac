import SwiftUI

extension View {
    func ghostControl() -> some View {
        self.controlSize(.regular).tint(GhostPalette.accent)
    }
}
