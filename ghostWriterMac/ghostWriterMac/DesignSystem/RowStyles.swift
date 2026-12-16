import SwiftUI

extension View {
    func ghostRow() -> some View {
        font(GhostType.body)
            .padding(.vertical, GhostSpace.small)
            .contentShape(Rectangle())
    }
}
