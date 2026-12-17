import SwiftUI

struct EditorStatusBar: View {
    let status: EditorStatusController

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Text(status.value)
                .font(GhostType.detail)
                .foregroundStyle(GhostPalette.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, GhostSpace.section)
                .padding(.vertical, GhostSpace.small)
        }
        .background(GhostPalette.panel)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Status Bar")
        .accessibilityValue(Text(verbatim: status.value))
    }
}
