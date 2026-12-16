import SwiftUI

extension View {
    func ghostIcon() -> some View {
        font(GhostType.symbol)
            .imageScale(.large)
            .frame(minWidth: GhostSize.icon, minHeight: GhostSize.icon)
    }
}
