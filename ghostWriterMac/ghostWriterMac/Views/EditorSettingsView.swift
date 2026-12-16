import SwiftUI

struct EditorSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Picker("Text Zoom", selection: $settings.zoom) {
            ForEach(TextZoom.levels, id: \.self) { value in
                Text("\(value)%").tag(value)
            }
        }
        .ghostSettingsPane("Editor")
    }
}
