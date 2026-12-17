import SwiftUI

struct EditorStatusBar: View {
    let status: EditorStatusController

    var body: some View {
        Text(status.value)
            .font(GhostType.detail)
            .foregroundStyle(GhostPalette.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, GhostSpace.section)
            .padding(.vertical, GhostSpace.small)
            .background(GhostPalette.panel)
            .overlay(alignment: .top) { Divider() }
            .accessibilityLabel("Status Bar")
            .accessibilityValue(status.value)
    }
}
