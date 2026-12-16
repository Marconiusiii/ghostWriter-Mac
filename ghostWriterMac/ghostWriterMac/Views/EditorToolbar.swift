import AppKit

final class EditorToolbar: NSObject, NSToolbarDelegate {
    private let session: EditorSession
    private let store: DocumentStore
    private let settings: AppSettings
    private let render = NSToolbarItem.Identifier("editor.render")
    private weak var renderItem: NSToolbarItem?
    private let newDocument = NSToolbarItem.Identifier("editor.new")
    private let save = NSToolbarItem.Identifier("editor.save")
    private let export = NSToolbarItem.Identifier("editor.export")

    init(session: EditorSession, store: DocumentStore, settings: AppSettings) {
        self.session = session
        self.store = store
        self.settings = settings
        super.init()
        session.render.modeChanged = { [weak self] showing in
            if let self, let item = renderItem { configure(item, showing: showing) }
        }
    }

    private func configure(_ item: NSToolbarItem, showing: Bool) {
        if showing {
            item.ghostAction("Editor", symbol: "pencil.line", action: #selector(showEditor))
        } else {
            item.ghostAction("Render", symbol: "doc.richtext", action: #selector(renderDocument))
        }
    }

    func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "Editor Toolbar")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        return toolbar
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [newDocument, save, render, export, .flexibleSpace, .space]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [newDocument, .flexibleSpace, save, render, export]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        item.target = self
        switch id {
        case newDocument:
            item.ghostAction("New Document", symbol: "square.and.pencil", action: #selector(create))
        case save:
            item.ghostAction("Save", symbol: "square.and.arrow.down", action: #selector(saveDocument))
        case render:
            if flag { renderItem = item }
            configure(item, showing: session.render.isShowing)
        case export:
            item.ghostAction("Export", symbol: "square.and.arrow.up", action: #selector(exportDocument))
        default: return nil
        }
        return item
    }

    @objc private func renderDocument() { session.renderDocument(store: store, settings: settings) }
    @objc private func showEditor() { session.render.showEditor() }
    @objc private func create() { session.sheet = .document }
    @objc private func saveDocument() { session.save() }
    @objc private func exportDocument() { session.sheet = .export }
}
