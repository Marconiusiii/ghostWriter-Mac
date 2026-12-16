import SwiftUI

// The single SwiftUI Window scene supplies the Library entry in Window.
// These document-opening commands belong to File and apply only in the Library.
struct WindowCommands: Commands {
    @FocusedValue(\.library) private var library

    var body: some Commands {
        CommandGroup(after: .newItem) {
            if let library, library.location != .deleted {
                Button("Open") {
                    if let url = library.selected { library.open(url) }
                }
                .keyboardShortcut("o")
                .disabled(library.selected == nil || library.sheet != nil)
                if let url = library.selected {
                    Button("Open in New Window") { library.open(url, in: .windows) }
                        .disabled(library.sheet != nil)
                    Button("Open in New Tab") { library.open(url, in: .tabs) }
                        .disabled(library.sheet != nil)
                }
            }
        }
    }
}
