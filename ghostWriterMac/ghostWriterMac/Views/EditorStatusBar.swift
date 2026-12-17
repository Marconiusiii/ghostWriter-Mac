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
        .accessibilityRepresentation {
            // Static text is read by value on macOS. Keep the name here only,
            // separate from the statistics requested by the keyboard command.
            if status.value.isEmpty {
                Text("Status Bar")
            } else {
                Text("Status Bar, \(status.value)")
            }
        }
    }
}
