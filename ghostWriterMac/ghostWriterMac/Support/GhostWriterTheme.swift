import SwiftUI

extension View {
    func ghostTheme(_ settings: AppSettings) -> some View {
        environment(settings)
            .tint(GhostPalette.accent)
            .preferredColorScheme(settings.appearance.scheme)
            .background(GhostPalette.page.ignoresSafeArea())
            .onAppear { settings.appearance.apply() }
    }

    func ghostHeading() -> some View {
        font(GhostType.heading)
            .foregroundStyle(GhostPalette.text)
            .accessibilityAddTraits(.isHeader)
    }
}
