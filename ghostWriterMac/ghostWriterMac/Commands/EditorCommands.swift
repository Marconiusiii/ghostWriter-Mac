import SwiftUI

private struct LibrarySearchKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var searchLibrary: (() -> Void)? {
        get { self[LibrarySearchKey.self] }
        set { self[LibrarySearchKey.self] = newValue }
    }
}

struct EditorCommands: Commands {
    @FocusedValue(\.searchLibrary) private var searchLibrary
    let editors: EditorWindowManager

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            ForEach(InsertionChoice.indentation) { choice in
                Button(choice.title) { editors.insertion?.perform(choice) }
                    .keyboardShortcut(choice.shortcut)
                    .disabled(editors.insertion == nil)
            }
            Divider()
            if let searchLibrary, editors.active == nil {
                Button("Search Documents", action: searchLibrary).keyboardShortcut("f")
            } else {
                Menu("Find") {
                    Button("Find...") { find(.showFindInterface) }.keyboardShortcut("f")
                    Button("Find and Replace...") { find(.showReplaceInterface) }
                        .keyboardShortcut("f", modifiers: [.command, .option])
                        .disabled(editors.renderFocused)
                    Button("Find Next") { find(.nextMatch) }.keyboardShortcut("g")
                    Button("Find Previous") { find(.previousMatch) }
                        .keyboardShortcut("g", modifiers: [.command, .shift])
                    Button("Use Selection for Find") { find(.setSearchString) }
                        .keyboardShortcut("e", modifiers: [.command, .control])
                }
                .disabled(editors.active == nil || editors.active?.sheet != nil ||
                          (editors.renderFocused && editors.renderSearch?.web == nil))
            }
        }
    }

    private func find(_ action: NSTextFinder.Action) {
        if editors.renderFocused {
            editors.renderSearch?.find(action)
            return
        }
        let item = NSMenuItem()
        item.tag = Int(action.rawValue)
        NSApp.sendAction(#selector(NSTextView.performTextFinderAction(_:)), to: nil, from: item)
    }
}
