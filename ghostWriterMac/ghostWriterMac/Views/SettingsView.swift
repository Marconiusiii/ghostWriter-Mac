import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            AppearanceSettingsView()
                .tabItem { Label("Appearance", systemImage: "circle.lefthalf.filled") }
            Picker("Text Zoom", selection: $settings.zoom) {
                ForEach(TextZoom.levels, id: \.self) { value in
                    Text("\(value)%").tag(value)
                }
            }
            .ghostSettingsPane()
            .tabItem { Label("Editor", systemImage: "textformat.size") }
        }
        .fixedSize()
    }
}
