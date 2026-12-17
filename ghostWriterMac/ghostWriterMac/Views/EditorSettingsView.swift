import SwiftUI

struct EditorSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Picker("Text Zoom", selection: $settings.zoom) {
                ForEach(TextZoom.levels, id: \.self) { value in
                    Text("\(value)%").tag(value)
                }
            }
            .tint(GhostPalette.accent)
            Picker("Editor Verbosity", selection: $settings.editorVerbosity) {
                ForEach(EditorVerbosity.allCases, id: \.self) { level in
                    Text(level.rawValue).tag(level)
                }
            }
            .tint(GhostPalette.accent)
            Toggle("Automatic Lists", isOn: $settings.automaticLists)
                .toggleStyle(.checkbox)
            Picker("Indentation", selection: $settings.indentUnit) {
                ForEach(IndentUnit.allCases) { unit in
                    Text(unit.label).tag(unit)
                }
            }
            .tint(GhostPalette.accent)
        }
        .ghostSettingsPane("Editor")
    }
}
