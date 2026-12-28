import SwiftUI
import UniformTypeIdentifiers

struct LibrarySidebar: View {
	let store: DocumentStore

	var body: some View {
		List(selection: Binding<Location?>(get: { store.location }, set: store.navigate)) {
			Label("All Documents", systemImage: "doc.on.doc")
				.ghostRow().tag(Location.all)
				.onDrop(of: [.utf8PlainText], delegate: LibraryDrop(drag: store.documentDrag))
			Label(store.storage.name, systemImage: store.storage.cloud ? "icloud" : "internaldrive")
				.ghostRow().tag(Location.folder(store.root))
				.folderDestination(store: store, url: store.root, name: store.storage.name)
				.accessibilityActions { ExportCompilationButton(store: store, folder: store.root) }
				.contextMenu {
					Button("New Library Document") { store.sheet = .document(store.root) }
					Button("New Folder") { store.sheet = .folder(store.root) }
					Divider()
					ExportCompilationButton(store: store, folder: store.root)
				}
			OutlineGroup(store.folders, children: \.children) { folder in
				LibraryFolderRow(store: store, url: folder.id)
					.tag(Location.folder(folder.id))
			}
			Label("Recently Deleted", systemImage: "trash")
				.ghostRow().tag(Location.deleted)
				.onDrop(of: [.utf8PlainText], delegate: LibraryDrop(drag: store.documentDrag))
		}
		.listStyle(.sidebar)
		.ghostList("Library")
		.navigationSplitViewColumnWidth(ideal: GhostSize.sidebar)
	}
}

private struct LibraryFolderRow: View {
	let store: DocumentStore
	let url: URL

	var body: some View {
		let details = store.metadata.details(for: url)
		Label(url.libraryTitle, systemImage: "folder")
			.ghostRow()
			.folderDestination(store: store, url: url, name: url.lastPathComponent)
			.accessibilityValue(Text(details.included ? "Included in Compilations" : "Excluded from Compilations"))
			.accessibilityActions { ExportCompilationButton(store: store, folder: url) }
			.accessibilityAction(named: Text(details.compilationAction)) {
				store.metadata.toggleInclusion(url)
			}
			.contextMenu { FolderContextMenu(store: store, url: url, includeExport: true) }
	}
}
