import SwiftUI

struct FolderContextMenu: View {
	let store: DocumentStore
	let url: URL
	var includeExport = false

	var body: some View {
		Button("Open") { store.navigate(.folder(url)) }
		if !store.isRoot(url) {
			Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
			Button("Copy") { store.clipboard.copy([url], from: store) }
		}
		PasteLibraryItems(store: store, folder: url)
		Divider()
		FolderCountButton(store: store, folder: url)
		if includeExport { ExportCompilationButton(store: store, folder: url) }
		Button(store.metadata.details(for: url).compilationAction) {
			store.metadata.toggleInclusion(url)
		}
		Divider()
		LibraryActions(store: store, url: url)
	}
}
