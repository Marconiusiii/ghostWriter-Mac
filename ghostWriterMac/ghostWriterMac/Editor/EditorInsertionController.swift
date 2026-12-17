import AppKit

final class EditorInsertionController: NSObject, NSMenuItemValidation {
    private weak var text: NSTextView?
    private let session: EditorSession
    private let settings: AppSettings

    init(text: NSTextView?, session: EditorSession, settings: AppSettings) {
        self.text = text
        self.session = session
        self.settings = settings
    }

    var editorFocused: Bool {
        guard let text else { return false }
        return text.window?.firstResponder === text
    }

    var available: Bool {
        guard let text, let window = text.window else { return false }
        return window.isKeyWindow && editorFocused && window.attachedSheet == nil &&
            session.sheet == nil && !session.closed && !session.cloudDisconnected &&
            text.isEditable && !text.hasMarkedText() && text.selectedRanges.count == 1
    }

    func perform(_ choice: InsertionChoice) {
        guard available, let text else { return }
        let selection = text.selectedRange()
        switch choice.action {
        case .edit(let command):
            apply(command, selection: selection)
        case .sheet(let sheet):
            session.linkText = sheet == .link ? (text.string as NSString).substring(with: selection) : ""
            session.finishInsertion = { [weak self] command in
                self?.apply(command, selection: selection)
            }
            session.present(sheet, inRender: false)
        }
    }

    private func apply(_ command: MarkdownInsertionCommand, selection: NSRange) {
        guard let text, text.isEditable, !text.hasMarkedText(), !session.closed, !session.cloudDisconnected,
              let source = text.textStorage?.mutableString,
              let edit = MarkdownEdit(command, in: source, selected: selection,
                                      unit: settings.indentUnit) else { return }
        text.breakUndoCoalescing()
        text.insertText(edit.replacement, replacementRange: edit.range)
        text.setSelectedRange(edit.selection)
        text.scrollRangeToVisible(edit.selection)
        text.breakUndoCoalescing()
    }

    func continueList() -> Bool {
        guard settings.automaticLists, available, let text else { return false }
        let selection = text.selectedRange()
        guard selection.length == 0, let source = text.textStorage?.mutableString,
              let edit = ListContinuation.editorReturn(in: source, at: selection.location) else { return false }
        text.insertText(edit.text, replacementRange: edit.range)
        return true
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { available }

    @objc private func choose(_ item: NSMenuItem) {
        if let choice = item.representedObject as? InsertionChoice { perform(choice) }
    }

    private func item(_ choice: InsertionChoice) -> NSMenuItem {
        let item = NSMenuItem(title: choice.title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = choice
        return item
    }

    func menu() -> NSMenu {
        let menu = NSMenu(title: "Insert")
        for section in InsertionSection.sections {
            if section.title.isEmpty {
                for choice in section.choices { menu.addItem(item(choice)) }
            } else {
                let parent = NSMenuItem(title: section.title, action: nil, keyEquivalent: "")
                let submenu = NSMenu(title: section.title)
                for choice in section.choices { submenu.addItem(item(choice)) }
                parent.submenu = submenu
                menu.addItem(parent)
            }
        }
        return menu
    }

    func extend(_ context: NSMenu) {
        let insert = NSMenuItem(title: "Insert", action: nil, keyEquivalent: "")
        insert.submenu = menu()
        context.addItem(.separator())
        context.addItem(insert)
        if let text, text.selectedRange().length > 0 {
            for choice in InsertionSection.emphasis { context.addItem(item(choice)) }
        }
    }

    func showMenu() {
        guard available, let text, let window = text.window else { return }
        let rect = text.firstRect(forCharacterRange: text.selectedRange(), actualRange: nil)
        let point = window.convertPoint(fromScreen: NSPoint(x: rect.minX, y: rect.minY))
        menu().popUp(positioning: nil, at: text.convert(point, from: nil), in: text)
    }
}
