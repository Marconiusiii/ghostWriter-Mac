import SwiftUI

private struct LibraryKey: FocusedValueKey {
	typealias Value = DocumentStore
}

extension FocusedValues {
	var library: DocumentStore? {
		get { self[LibraryKey.self] }
		set { self[LibraryKey.self] = newValue }
	}
}

protocol DocumentCommands: Commands {
	var editors: EditorWindowManager { get }
	var library: DocumentStore? { get }
}

extension DocumentCommands {
	var active: EditorSession? {
		guard let session = editors.active, session.sheet == nil else { return nil }
		return session
	}

	var store: DocumentStore? {
		guard editors.active == nil, let library, !library.working, !library.disconnected, library.sheet == nil else { return nil }
		return library
	}
}

struct FileCommands: DocumentCommands {
	@Environment(\.openWindow) private var openWindow
	private var designer: PresentationStyleWindowController? { PresentationStyleWindowController.windows.active }
	@FocusedValue(\.styler) private var styler
	let editors: EditorWindowManager
	@FocusedValue(\.library) var library
	@FocusedValue(\.movingDocument) private var movingDocument

	var body: some Commands {
		CommandGroup(replacing: .newItem) {
			if let styler {
				Button("New Style…", action: styler.newStyle).keyboardShortcut("n")
			} else {
				Button("New Document") { editors.newDocument() }.keyboardShortcut("n")
			}
			Button("New Library Document...") {
				if let active { active.present(.document, inRender: editors.renderActive) }
				else if let store { store.sheet = .document(store.directory) }
			}
			.keyboardShortcut("n", modifiers: [.command, .option])
			.disabled(editors.store.disconnected || editors.store.working || (store == nil && active == nil))
			Button("New Folder...") {
				if let store { store.sheet = .folder(store.directory) }
			}
			.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(store == nil)
			Button("Open...") { editors.openPanel() }
				.keyboardShortcut("o")
			Button("Import...") {
				editors.importDocuments { openWindow(id: "library") }
			}
			.keyboardShortcut("i", modifiers: [.command, .option])
			.disabled(editors.importController != nil || editors.active?.sheet != nil || library?.sheet != nil)
			Button("Allow Folder Access...") {
				if let file = active?.externalURL {
					editors.settings.projectFolders.chooseFolder(containing: file)
				}
			}
			.disabled(active?.externalURL == nil)
		}
		// Resolve the key window at invocation, even during a change of scene.
		// performClose still consults the editor's save delegate.
		CommandGroup(replacing: .saveItem) {
			Button("Close") {
				guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
						window.attachedSheet == nil, window.styleMask.contains(.closable) else { return }
				window.performClose(nil)
			}
			.keyboardShortcut("w")
			Button("Close All") {
				let windows = NSApp.windows.filter {
					$0.isMainWindow || $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized || $0.tabGroup != nil)
				}
				Task { @MainActor in
					for window in windows where window.styleMask.contains(.closable) && window.attachedSheet == nil {
						if let styler = window.windowController as? PresentationStyleWindowController {
							guard await styler.reviewAndClose() else { break }
						} else if let editor = window.windowController as? EditorWindowController {
							guard await editor.reviewAndClose() else { break }
						} else {
							window.performClose(nil)
						}
					}
				}
			}
			.keyboardShortcut("w", modifiers: [.command, .option])
			Divider()
			if let designer {
				Button("Save Style") { designer.save() }.keyboardShortcut("s").disabled(!designer.session.canSave)
			} else {
				Button("Save") { if let active { editors.save(active) } }
					.keyboardShortcut("s").disabled(active == nil)
			}
			Button("Save to Library...") {
				if let active, active.libraryURL == nil { editors.saveToLibrary(active) }
			}
			.keyboardShortcut("s", modifiers: [.command, .option])
			.disabled(active == nil || active?.libraryURL != nil || editors.store.disconnected || editors.store.working)
			if let styler {
				if let entry = styler.selected {
					Button("Duplicate Style…") { styler.perform(.duplicate, entry) }.keyboardShortcut("d")
					if !entry.builtIn {
						Button("Edit Style") { styler.perform(.edit, entry) }
						Button("Rename Style…") { styler.perform(.rename, entry) }
						Button("Delete Style…", role: .destructive) { styler.perform(.delete, entry) }
							.keyboardShortcut(.delete, modifiers: .command)
					}
				}
			} else if let active, let url = active.libraryURL {
				Button("Rename...") { active.present(.rename, inRender: editors.renderActive) }
				Button("Duplicate") { editors.store.duplicate(url, from: active) }
			} else if let store {
				if let url = store.selected {
					Button("Rename...") { store.sheet = .rename(url) }
					Button("Duplicate") { store.duplicate(url) }
					if movingDocument == url {
						DocumentMovementActions(store: store, url: url, files: store.siblings(of: url), shortcuts: true)
					}
					Button("Move To...") { store.sheet = .move(url) }
						.keyboardShortcut(movingDocument == url ? KeyboardShortcut("m", modifiers: [.command, .shift]) : nil)
					Button("Move to Trash", role: .destructive) { store.discard(url) }
				}
				if store.directory != store.root {
					Menu("Folder") { FolderContextMenu(store: store, url: store.directory) }
				}
				if store.location == .deleted, let url = store.trashSelection {
					TrashActions(store: store, url: url)
				}
			}
			Divider()
			Button("Export...") {
				if let active { active.present(.export, inRender: editors.renderActive) }
				else if let store, let url = store.selectedDocument { store.sheet = .export(url) }
			}
			.keyboardShortcut("e").disabled(active == nil && store?.selectedDocument == nil)
			if let store, case .folder(let folder) = store.location {
				ExportCompilationButton(store: store, folder: folder)
			}
		}
	}
}
