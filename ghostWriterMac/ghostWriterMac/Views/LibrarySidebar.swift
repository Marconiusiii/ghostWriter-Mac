import SwiftUI
import UniformTypeIdentifiers

struct LibrarySidebar: View {
	let store: DocumentStore
	@Environment(\.controlActiveState) private var state
	@State private var sidebarHeight: CGFloat = 0
	@State private var overlap: CGFloat = 0

	// A full-height sidebar can account for the title but miss the
	// expanded toolbar. Only add the portion still under the toolbar.
	private func updateInset() {
		guard state == .key, let window = NSApp.keyWindow else { return }
		overlap = max(0, sidebarHeight - window.contentLayoutRect.height)
	}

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
					PasteLibraryItems(store: store, folder: store.root)
					Divider()
					ExportCompilationButton(store: store, folder: store.root)
				}
			SidebarFolders(store: store, folders: store.folders)
			Label("Recently Deleted", systemImage: "trash")
				.ghostRow().tag(Location.deleted)
				.onDrop(of: [.utf8PlainText], delegate: LibraryDrop(drag: store.documentDrag))
		}
		.listStyle(.sidebar)
		.ghostList("Sidebar")
		.safeAreaPadding(.top, overlap)
		.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
			sidebarHeight = height
			updateInset()
		}
		.onChange(of: state, initial: true) { _, _ in updateInset() }
		.navigationSplitViewColumnWidth(ideal: GhostSize.sidebar)
	}
}

private struct SidebarFolders: View {
	let store: DocumentStore
	let folders: [LibraryFolder]

	var body: some View {
		ForEach(folders) { folder in
			if let children = folder.children {
				DisclosureGroup(isExpanded: Binding(
					get: { store.sidebarExpansion.contains(folder.id) },
					set: { expanded in
						if expanded { store.sidebarExpansion.insert(folder.id) }
						else { store.sidebarExpansion.remove(folder.id) }
					}
				)) {
					SidebarFolders(store: store, folders: children)
				} label: {
					LibraryFolderRow(store: store, url: folder.id)
				}
				.tag(Location.folder(folder.id))
			} else {
				LibraryFolderRow(store: store, url: folder.id)
					.tag(Location.folder(folder.id))
			}
		}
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
