import SwiftUI

struct EditorCommands: Commands {
    let editors: EditorWindowManager

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Menu("Find") {
                Button("Find...") { find(.showFindInterface) }.keyboardShortcut("f")
                Button("Find and Replace...") { find(.showReplaceInterface) }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                Button("Find Next") { find(.nextMatch) }.keyboardShortcut("g")
                Button("Find Previous") { find(.previousMatch) }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Use Selection for Find") { find(.setSearchString) }
                    .keyboardShortcut("e", modifiers: [.command, .control])
            }
            .disabled(editors.active == nil || editors.active?.sheet != nil)
        }
    }

    private func find(_ action: NSTextFinder.Action) {
        let item = NSMenuItem()
        item.tag = Int(action.rawValue)
        NSApp.sendAction(#selector(NSTextView.performTextFinderAction(_:)), to: nil, from: item)
    }
}
