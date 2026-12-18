import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var fontPanel = EditorFontPanel()

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            VStack(alignment: .leading, spacing: GhostSpace.row) {
                Text("Application Appearance").ghostHeading()
                Picker("Application Appearance", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: GhostSpace.row) {
                Text("Editor Colors").ghostHeading()
                EditorPalettePicker(dark: false, palette: $settings.editorAppearance.light)
                EditorPalettePicker(dark: true, palette: $settings.editorAppearance.dark)
            }
            VStack(alignment: .leading, spacing: GhostSpace.row) {
                Text("Editor Font").ghostHeading()
                Picker("Font", selection: $settings.editorAppearance.font) {
                    ForEach(WritingFont.allCases, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.menu)
                if settings.editorAppearance.font == .custom {
                    HStack(spacing: GhostSpace.row) {
                        Button("Choose Font...") { fontPanel.show(for: settings) }.ghostSecondary()
                        let font = GhostType.editor(zoom: 100, appearance: settings.editorAppearance)
                        Text(verbatim: font.displayName ?? font.fontName)
                    }
                }
                Stepper(value: Binding(
                    get: { settings.editorAppearance.baseSize },
                    set: { settings.editorAppearance.pointSize = $0 }
                ), in: GhostSize.editorPointSizes) {
                    Text("Font Size")
                    Text("\(settings.editorAppearance.baseSize.formatted()) pt")
                        .monospacedDigit()
                }
                .accessibilityValue(Text("\(settings.editorAppearance.baseSize.formatted()) points"))
            }
            Button("Restore Editor Appearance Defaults") {
                fontPanel.close()
                settings.editorAppearance = EditorAppearance()
            }
            .ghostSecondary()
        }
        .ghostSettingsPane("Appearance")
        .onChange(of: settings.editorAppearance.font) { _, choice in
            if choice != .custom { fontPanel.close() }
        }
        .onChange(of: settings.editorAppearance.pointSize) { _, _ in fontPanel.syncFont() }
        .onDisappear { fontPanel.close() }
    }
}

private struct EditorPalettePicker: View {
    let dark: Bool
    @Binding var palette: EditorAppearance.Palette
    @State private var customizing = false

    var body: some View {
        Picker(dark ? "Dark Mode Theme" : "Light Mode Theme", selection: $palette.theme) {
            ForEach(WritingTheme.allCases, id: \.self) { theme in
                Text(theme.title).tag(theme)
            }
        }
        .pickerStyle(.menu)
        if palette.theme == .custom {
            Button(dark ? "Customize Dark Mode Colors..." : "Customize Light Mode Colors...") {
                customizing = true
            }
            .ghostSecondary()
            .sheet(isPresented: $customizing) {
                EditorColorSettingsView(dark: dark, colors: palette.custom ?? GhostPalette.writing.snapshot(dark: dark)) {
                    palette.custom = $0
                    customizing = false
                }
            }
        }
    }
}
