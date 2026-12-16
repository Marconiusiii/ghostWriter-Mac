#if DEBUG
import SwiftUI

private struct ComponentGallery: View {
    @State private var value = "Winter journal"
    @State private var enabled = true
    @State private var size = 100.0
    @State private var settings = AppSettings()

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Document settings").ghostHeading()
            Label("Journal", systemImage: "folder").ghostRow()
            TextField("Name", text: $value).ghostField()
            Toggle("Include in compilation", isOn: $enabled).ghostControl()
            Slider(value: $size, in: 75...400) { Text("Text Zoom") }.ghostControl()
            HStack {
                Button("New", systemImage: "square.and.pencil") {}.ghostToolbarAction()
                Button("Cancel") {}.ghostSecondary()
                Button("Save") {}.ghostPrimary().disabled(!enabled)
            }
            AppearanceSettingsView()
        }
        .padding(GhostSpace.margin)
        .ghostTheme(settings)
    }
}

#Preview("Native controls") { ComponentGallery() }
#endif
