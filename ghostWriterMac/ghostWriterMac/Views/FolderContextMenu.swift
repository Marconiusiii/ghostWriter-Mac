import SwiftUI

struct FolderContextMenu: View {
	let store: DocumentStore
	let url: URL
	var includeExport = false

	var body: some View {
		Button("Open") { store.navigate(.folder(url)) }
		Divider()
		if includeExport { ExportCompilationButton(store: store, folder: url) }
		Button(store.metadata.details(for: url).compilationAction) {
			store.metadata.toggleInclusion(url)
		}
		Divider()
		LibraryActions(store: store, url: url)
	}
}
