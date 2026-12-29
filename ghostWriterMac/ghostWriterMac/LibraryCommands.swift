import SwiftUI

struct LibraryActions: View {
	let store: DocumentStore
	let url: URL

	var body: some View {
		if url.hasDirectoryPath {
			Button("New Library Document") { store.sheet = .document(url) }
			Button("New Folder") { store.sheet = .folder(url) }
			Divider()
		}
		Button("Rename...") { store.sheet = .rename(url) }
		Button("Duplicate") { store.duplicate(url) }
		if url.hasDirectoryPath { Button("Move To...") { store.sheet = .move([url]) } }
		if !url.hasDirectoryPath {
			Button("Export...") { store.sheet = .export(url) }
		}
		Divider()
		Button("Move to Trash", role: .destructive) { store.discard(url) }
	}
}

struct TrashActions: View {
	let store: DocumentStore
	let url: URL

	var body: some View {
		Button("Restore") { store.restore(url) }
		Button("Delete Permanently...", role: .destructive) { store.permanentDeletion = url }
	}
}

struct DocumentMetadataActions: View {
	let store: DocumentStore
	let url: URL

	var body: some View {
		let details = store.metadata.details(for: url)
		Button(details.pinAction) { store.metadata.togglePin(url) }
		Button(details.compilationAction) { store.metadata.toggleInclusion(url) }
	}
}

private struct LibraryOpenKey: FocusedValueKey {
	typealias Value = () -> Void
}

private struct LibraryBrowserKey: FocusedValueKey {
	typealias Value = DocumentStore
}

extension FocusedValues {
	var libraryOpen: (() -> Void)? {
		get { self[LibraryOpenKey.self] }
		set { self[LibraryOpenKey.self] = newValue }
	}

	var libraryBrowser: DocumentStore? {
		get { self[LibraryBrowserKey.self] }
		set { self[LibraryBrowserKey.self] = newValue }
	}
}

struct PasteLibraryItems: View {
	let store: DocumentStore
	let folder: URL

	var body: some View {
		if store.clipboard.hasFiles {
			Button("Paste") { store.clipboard.paste(into: folder, in: store, moving: false) }
			Button("Move Here") { store.clipboard.paste(into: folder, in: store, moving: true) }
		}
	}
}

struct LibrarySelectionActions: View {
	let store: DocumentStore
	let urls: [URL]
	var shortcuts = false

	var body: some View {
		if !urls.isEmpty {
			if !shortcuts {
				if urls.allSatisfy({ !$0.hasDirectoryPath }) {
					Button("Open") { store.openItems(urls) }
				}
				Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
				Button("Copy") { store.clipboard.copy(urls, from: store) }
			}
			if urls.count == 1, let url = urls.first {
				Button("Rename...") { store.sheet = .rename(url) }
			}
			Button("Duplicate") { store.transfer(urls, operation: .duplicate) }
				.keyboardShortcut(shortcuts ? KeyboardShortcut("d") : nil)
			if let url = urls.first {
				DocumentMovementActions(store: store, url: url, files: store.siblings(of: url),
					shortcuts: shortcuts, selection: urls)
			}
			Button("Move To...") { store.sheet = .move(urls) }
				.keyboardShortcut(shortcuts ? KeyboardShortcut("m", modifiers: [.command, .shift]) : nil)
			Button("Move to Trash", role: .destructive) { store.transfer(urls, operation: .trash) }
				.keyboardShortcut(shortcuts ? KeyboardShortcut(.delete, modifiers: .command) : nil)
		}
	}
}

struct DocumentMovementActions: View {
	let store: DocumentStore
	let url: URL
	let files: [URL]
	var shortcuts = false
	var selection: [URL] = []

	@ViewBuilder var body: some View {
		if selection.count > 1 {
			if let order = store.currentOrder(for: url, selection: Set(selection)) {
				if order.placement(for: .up) != nil { action(.up, .upArrow) }
				if order.placement(for: .down) != nil { action(.down, .downArrow) }
				if order.placement(for: .top) != nil { action(.top, .upArrow, end: true) }
				if order.placement(for: .bottom) != nil { action(.bottom, .downArrow, end: true) }
			}
		} else if store.canReorder(url), let index = files.firstIndex(of: url) {
			let pinned = store.metadata.details(for: url).pinned
			let up = index > 0 && store.metadata.details(for: files[index - 1]).pinned == pinned
			let down = index + 1 < files.count && store.metadata.details(for: files[index + 1]).pinned == pinned
			if up { action(.up, .upArrow) }
			if down { action(.down, .downArrow) }
			if up { action(.top, .upArrow, end: true) }
			if down { action(.bottom, .downArrow, end: true) }
		}
	}

	private func action(_ step: DocumentStep, _ key: KeyEquivalent, end: Bool = false) -> some View {
		// The list handles single steps directly to avoid speaking a menu
		// command name before the neighboring document's name.
		Button(step.rawValue) { store.moveSelection(selection.isEmpty ? [url] : selection, step: step) }
			.keyboardShortcut(shortcuts && end ? KeyboardShortcut(key, modifiers: [.command, .control, .shift]) : nil)
	}
}

struct FolderCountButton: View {
	let store: DocumentStore
	let folder: URL

	var body: some View {
		Button("Total Word Count") { store.sheet = .folderCount(folder) }
	}
}

struct DocumentLanguageButton: View {
	let store: DocumentStore
	let url: URL

	var body: some View {
		Button("Document Language…") { store.sheet = .language(url) }
	}
}

struct ExportCompilationButton: View {
	let store: DocumentStore
	let folder: URL

	var body: some View {
		Button("Export Compilation…") { store.presentCompilation(in: folder) }
	}
}

struct LibraryContextActions: View {
	let store: DocumentStore
	let urls: Set<URL>

	@ViewBuilder var body: some View {
		if urls.isEmpty {
			PasteLibraryItems(store: store, folder: store.directory)
		} else if urls.count > 1 {
			LibrarySelectionActions(store: store, urls: store.orderedItems(urls))
		} else if let url = urls.first {
			if url.hasDirectoryPath {
				FolderContextMenu(store: store, url: url, includeExport: true)
				DocumentMovementActions(store: store, url: url, files: store.siblings(of: url))
			} else {
				DocumentContextMenu(store: store, url: url, files: store.siblings(of: url))
			}
		}
	}
}
