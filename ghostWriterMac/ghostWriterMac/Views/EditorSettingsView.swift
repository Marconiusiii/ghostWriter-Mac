import SwiftUI

struct EditorSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: GhostSpace.section) {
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
