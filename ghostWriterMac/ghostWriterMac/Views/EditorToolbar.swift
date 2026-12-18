import AppKit

final class EditorToolbar: NSObject, NSToolbarDelegate {
	private let session: EditorSession
	private weak var manager: EditorWindowManager?
	private let insertion: EditorInsertionController
	private let outline = NSToolbarItem.Identifier("editor.outline")
	private let insert = NSToolbarItem.Identifier("editor.insert")
	private let render = NSToolbarItem.Identifier("editor.render")
	private let newDocument = NSToolbarItem.Identifier("editor.new")
	private let save = NSToolbarItem.Identifier("editor.save")
	private let export = NSToolbarItem.Identifier("editor.export")

	init(session: EditorSession, manager: EditorWindowManager, insertion: EditorInsertionController) {
		self.insertion = insertion
		self.session = session
		self.manager = manager
		super.init()
	}

	// Menu-only items have no action for AppKit to validate.
	func updateInsert(in toolbar: NSToolbar?) {
		toolbar?.items.first { $0.itemIdentifier == insert }?.isEnabled = insertion.editorFocused
	}

	func makeToolbar() -> NSToolbar {
		let toolbar = NSToolbar(identifier: "Editor Toolbar")
		toolbar.delegate = self
		toolbar.allowsUserCustomization = true
		toolbar.autosavesConfiguration = true
		return toolbar
	}

	func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
		[newDocument, save, outline, insert, render, export, .flexibleSpace, .space]
	}

	func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
		[newDocument, .flexibleSpace, save, outline, insert, render, export]
	}

	func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
				willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
		if id == insert {
			let item = NSMenuToolbarItem(itemIdentifier: id)
			item.ghostLabel("Insert", symbol: "plus.circle")
			item.autovalidates = false
			item.isEnabled = insertion.editorFocused
			item.menu = insertion.menu()
			return item
		}
		let item = NSToolbarItem(itemIdentifier: id)
		item.target = self
		switch id {
		case newDocument:
			item.ghostAction("New Document", symbol: "square.and.pencil", action: #selector(create))
		case save:
			item.ghostAction("Save", symbol: "square.and.arrow.down", action: #selector(saveDocument))
		case outline:
			item.target = insertion
			item.ghostAction("Outline", symbol: "list.bullet.indent", action: #selector(EditorInsertionController.showOutline))
		case render:
			item.ghostAction("Render", symbol: "doc.richtext", action: #selector(renderDocument))
		case export:
			item.ghostAction("Export", symbol: "square.and.arrow.up", action: #selector(exportDocument))
		default: return nil
		}
		return item
	}

	@objc private func renderDocument() { if let manager { session.renderDocument(settings: manager.settings) } }
	@objc private func create() { manager?.newDocument() }
	@objc private func saveDocument() { manager?.save(session) }
	@objc private func exportDocument() { session.sheet = .export }
}
