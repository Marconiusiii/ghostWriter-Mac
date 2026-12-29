import SwiftUI

struct LibraryToolbar: ToolbarContent {
	let store: DocumentStore

	var body: some ToolbarContent {
		ToolbarItem(placement: .primaryAction) {
			Button("New Library Document", systemImage: GhostToolbarSymbol.newDocument.rawValue) {
				store.sheet = .document(store.directory)
			}
			.ghostToolbarAction()
		}
		ToolbarItem(placement: .primaryAction) {
			Button("New Folder", systemImage: GhostToolbarSymbol.newFolder.rawValue) {
				store.sheet = .folder(store.directory)
			}
			.ghostToolbarAction()
		}
	}
}
