import SwiftUI

struct DocumentContextMenu: View {
	let store: DocumentStore
	let url: URL

	var body: some View {
		Button("Open") { store.open(url) }
		Button("Open in New Window") { store.open(url, in: .windows) }
		Button("Open in New Tab") { store.open(url, in: .tabs) }
		Button("Show in Finder") {
			NSWorkspace.shared.activateFileViewerSelecting([url])
		}
		Divider()
		Button("Copy") { store.clipboard.copy([url], from: store) }
		PasteLibraryItems(store: store, folder: store.directory)
		Divider()
		Button("Word Count") { store.sheet = .wordCount(url) }
		DocumentLanguageButton(store: store, url: url)
		DocumentMetadataActions(store: store, url: url)
		Divider()
		DocumentMovementActions(store: store, url: url)
		Button("Move To...") { store.sheet = .move([url]) }
		Divider()
		LibraryActions(store: store, url: url)
	}
}
