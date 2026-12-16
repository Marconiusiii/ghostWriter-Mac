import SwiftUI

@main struct GhostWriterMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var settings = AppSettings()

    var body: some Scene {
        Window("ghostWriter Markdown", id: "library") {
            ContentView(store: delegate.store)
                .ghostTheme(settings)
        }
        .commands {
            FileCommands()
            EditorCommands()
            SidebarCommands()
            ViewCommands(settings: settings)
        }

        Settings {
            SettingsView().ghostTheme(settings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    lazy var store = DocumentStore()

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        store.save() ? .terminateNow : .terminateCancel
    }
}
