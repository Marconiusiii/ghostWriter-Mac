import SwiftUI

struct ApplicationCommands: Commands {
    let settings: AppSettings
    static let aboutID = "about"
    static let supportID = "support"

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .help) {
            Button("Markdown Reference") { MarkdownReferenceWindow.show(settings: settings) }
                .keyboardShortcut("2")
        }
        CommandGroup(replacing: .appInfo) {
            Button("About ghostWriter Markdown") { openWindow(id: Self.aboutID) }
            Button("Support ghostWriter...") { openWindow(id: Self.supportID) }
        }
    }
}
