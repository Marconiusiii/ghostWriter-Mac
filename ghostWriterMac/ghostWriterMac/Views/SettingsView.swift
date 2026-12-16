import SwiftUI

struct SettingsView: View {
    @Environment(\.controlActiveState) private var state
    let store: DocumentStore

    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            AppearanceSettingsView()
                .tabItem { Label("Appearance", systemImage: "circle.lefthalf.filled") }
            EditorSettingsView()
                .tabItem { Label("Editor", systemImage: "textformat.size") }
            RenderingSettingsView()
                .tabItem { Label("Rendering", systemImage: "doc.richtext") }
            LibrarySettingsView(store: store)
                .tabItem { Label("Library", systemImage: "books.vertical") }
        }
        .navigationTitle("Settings")
        .fixedSize()
        .onChange(of: state, initial: true) { _, current in
            guard current == .key else { return }
            NSApp.keyWindow?.labelNativeToolbar("Settings")
        }
    }
}
