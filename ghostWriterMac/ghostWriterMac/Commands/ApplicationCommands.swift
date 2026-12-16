import SwiftUI

struct ApplicationCommands: Commands {
    static let aboutID = "about"
    static let supportID = "support"

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About ghostWriter Markdown") { openWindow(id: Self.aboutID) }
            Button("Support ghostWriter...") { openWindow(id: Self.supportID) }
        }
    }
}
