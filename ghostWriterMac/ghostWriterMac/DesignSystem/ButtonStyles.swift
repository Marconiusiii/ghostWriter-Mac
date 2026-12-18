import SwiftUI

private struct PrimaryButtonAppearance: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .tint(GhostPalette.fill)
            .foregroundStyle(enabled ? GhostPalette.onFill : GhostPalette.text)
            // Preserve AppKit's disabled state while increasing the contrast
            // of its dimmed label against the opaque sheet surface.
            .background(enabled ? Color.clear : GhostPalette.page, in: .rect(cornerRadius: GhostSpace.small))
            .compositingGroup()
            .brightness(enabled ? 0 : (scheme == .dark ? 0.2 : -0.2))
            .contrast(enabled ? 1 : 2.85)
    }
}

extension View {
    func ghostPrimary() -> some View {
        modifier(PrimaryButtonAppearance())
    }

    func ghostSecondary() -> some View {
        buttonStyle(.bordered).ghostControl()
    }
}
