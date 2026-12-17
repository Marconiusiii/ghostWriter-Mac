import SwiftUI

struct RenderingSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var failure: String?

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Picker("Render Location", selection: $settings.renderLocation) {
                Text("Separate Window").tag(RenderLocation.window)
                Text("Split View").tag(RenderLocation.split)
            }
            .pickerStyle(.menu)
            .tint(GhostPalette.accent)
            DocumentStylePicker(title: "Default Document Style", style: Binding(
                get: { settings.defaultStyle },
                set: { if let style = $0 { settings.defaultStyle = style } }
            )) { failure = $0 }
            .pickerStyle(.menu)
            .tint(GhostPalette.accent)
            Toggle("Live Rendering", isOn: $settings.liveRendering)
                .toggleStyle(.checkbox)
            Toggle("Render Sound", isOn: $settings.renderSound)
                .toggleStyle(.checkbox)
        }
        .ghostSettingsPane("Rendering")
        .alert(failure ?? "", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) { Button("OK") {} }
    }
}
