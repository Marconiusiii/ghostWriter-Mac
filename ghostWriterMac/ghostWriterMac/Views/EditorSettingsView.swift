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
            .pickerStyle(.menu)
            .tint(GhostPalette.accent)
            VStack(alignment: .leading, spacing: GhostSpace.row) {
                Text("Status Bar").ghostHeading()
                Toggle("Show Status Bar", isOn: $settings.statusBarEnabled)
                DisclosureGroup("Customize Status Bar") {
                    VStack(alignment: .leading, spacing: GhostSpace.row) {
                        Toggle("Current Line and Column", isOn: $settings.statusOptions.lineAndColumn)
                        Toggle("Line Count", isOn: $settings.statusOptions.lineCount)
                        Toggle("Word Count", isOn: $settings.statusOptions.wordCount)
                        Toggle("Sentence Count", isOn: $settings.statusOptions.sentenceCount)
                        Toggle("Character Count", isOn: $settings.statusOptions.characterCount)
                        Toggle("Heading Level", isOn: $settings.statusOptions.headingLevel)
                        Toggle("Selected Word Count", isOn: $settings.statusOptions.selectedWordCount)
                        Toggle("Selected Character Count", isOn: $settings.statusOptions.selectedCharacterCount)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .toggleStyle(.checkbox)
        }
        .ghostSettingsPane("Editor")
    }
}
