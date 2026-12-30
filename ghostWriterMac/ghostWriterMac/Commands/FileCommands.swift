import SwiftUI

private struct LibraryKey: FocusedValueKey {
	typealias Value = DocumentStore
}

private struct LibraryExportKey: FocusedValueKey {
	typealias Value = LibraryExportFocus
}

extension FocusedValues {
	var libraryExportFocus: LibraryExportFocus? {
		get { self[LibraryExportKey.self] }
		set { self[LibraryExportKey.self] = newValue }
	}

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
	@FocusedValue(\.cssStylesheets) private var cssStylesheets
	@FocusedValue(\.wordStylesheets) private var wordStylesheets
	let editors: EditorWindowManager
	@FocusedValue(\.library) var library
	@FocusedValue(\.libraryBrowser) private var browser
	@FocusedValue(\.libraryExportFocus) private var exportFocus
	@FocusedValue(\.libraryOpen) private var openLibraryItems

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
			if let openLibraryItems {
				Button("Open", action: openLibraryItems)
					.keyboardShortcut("o")
				Button("Open File…") { editors.openPanel() }
					.keyboardShortcut("o", modifiers: [.command, .option])
			} else {
				Button("Open File…") { editors.openPanel() }
					.keyboardShortcut("o")
			}
			if let cssStylesheets {
				Button("Import Stylesheet…", action: cssStylesheets.startImport)
			} else if let wordStylesheets {
				Button("Import Stylesheet…", action: wordStylesheets.startImport)
			}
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
			if let cssStylesheets {
				CSSStylesheetActions(commands: cssStylesheets)
			} else if let wordStylesheets {
				WordStylesheetActions(commands: wordStylesheets, shortcuts: true)
			} else if let styler {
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
				if browser === store {
					LibrarySelectionActions(store: store, urls: store.orderedItems(store.selection), shortcuts: true)
				}
				if !store.isRoot(store.directory) {
					Menu("Folder") { FolderContextMenu(store: store, url: store.directory) }
				}
				if store.location == .deleted, let url = store.trashSelection {
					TrashActions(store: store, url: url)
				}
			}
			Divider()
			let target = store?.exportTarget(focus: exportFocus)
			Button(target?.hasDirectoryPath == true ? "Export Compilation…" : "Export…") {
				if let active { active.present(.export, inRender: editors.renderActive) }
				else { store?.presentExport(focus: exportFocus) }
			}
			.keyboardShortcut("e").disabled(active == nil && target == nil)
		}
	}
}
