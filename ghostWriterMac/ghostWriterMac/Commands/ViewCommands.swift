import SwiftUI

struct ViewCommands: Commands {
    @Bindable var settings: AppSettings
    let editors: EditorWindowManager
    private var unavailable: Bool { editors.active == nil || editors.active?.sheet != nil }

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Divider()
            Button("Zoom In") { settings.zoom = TextZoom.step(settings.zoom, by: 1) }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(unavailable || settings.zoom == TextZoom.levels.last)
            Button("Zoom Out") { settings.zoom = TextZoom.step(settings.zoom, by: -1) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(unavailable || settings.zoom == TextZoom.levels.first)
            Button("Actual Size") { settings.zoom = TextZoom.standard }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(unavailable)
            Menu("Text Zoom") {
                Button("Increase Text Size") { settings.zoom = TextZoom.step(settings.zoom, by: 1) }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(settings.zoom == TextZoom.levels.last)
                Divider()
                Picker("Text Zoom", selection: $settings.zoom) {
                    ForEach(TextZoom.levels, id: \.self) { percent in
                        Text("\(percent)%").tag(percent)
                    }
                }
                .pickerStyle(.inline)
            }
            .disabled(unavailable)
        }
    }
}
