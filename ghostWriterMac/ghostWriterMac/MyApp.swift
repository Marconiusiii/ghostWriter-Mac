import SwiftUI

@main struct GhostWriterMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Library", id: "library") {
            ContentView(store: delegate.editors.store)
                .ghostTheme(delegate.editors.settings)
        }
        .defaultSize(width: GhostSize.libraryWidth, height: GhostSize.defaultHeight)
        .commands {
            FileCommands(editors: delegate.editors)
            WindowCommands()
            EditorCommands(editors: delegate.editors)
            SidebarCommands()
            ViewCommands(settings: delegate.editors.settings, editors: delegate.editors)
        }

        Settings {
            SettingsView().ghostTheme(delegate.editors.settings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    lazy var editors = EditorWindowManager(store: DocumentStore(), settings: AppSettings())

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        editors.store.saveAll() ? .terminateNow : .terminateCancel
    }
}
