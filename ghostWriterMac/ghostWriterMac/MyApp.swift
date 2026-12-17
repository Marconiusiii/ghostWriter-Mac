import SwiftUI

@main struct GhostWriterMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("ghostWriter Markdown", id: "library") {
            ContentView(store: delegate.editors.store)
                .ghostTheme(delegate.editors.settings)
        }
        .defaultSize(width: GhostSize.libraryWidth, height: GhostSize.defaultHeight)
        .commands {
            ApplicationCommands()
            FileCommands(editors: delegate.editors)
            WindowCommands()
            EditorCommands(editors: delegate.editors)
            SidebarCommands()
            InsertionCommands(editors: delegate.editors)
            ViewCommands(settings: delegate.editors.settings, editors: delegate.editors)
        }

        Window("About ghostWriter Markdown", id: ApplicationCommands.aboutID) {
            AboutView().ghostTheme(delegate.editors.settings)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commandsRemoved()

        Window("Support ghostWriter", id: ApplicationCommands.supportID) {
            SupportView(store: delegate.support).ghostTheme(delegate.editors.settings)
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Settings {
            SettingsView(store: delegate.editors.store).ghostTheme(delegate.editors.settings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let support = SupportStore()
    lazy var editors = EditorWindowManager(store: DocumentStore(), settings: AppSettings())

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        editors.store.saveAll() ? .terminateNow : .terminateCancel
    }
}
