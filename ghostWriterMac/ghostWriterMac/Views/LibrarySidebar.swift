import SwiftUI

struct LibrarySidebar: View {
    let store: DocumentStore

    var body: some View {
        List(selection: Binding<Location?>(get: { store.location }, set: store.navigate)) {
            Label("All Documents", systemImage: "doc.on.doc")
                .ghostRow().tag(Location.all)
            Label(store.storage.name, systemImage: store.storage.cloud ? "icloud" : "internaldrive")
                .ghostRow().tag(Location.folder(store.root))
                .contextMenu {
                    Button("New Document") { store.sheet = .document(store.root) }
                    Button("New Folder") { store.sheet = .folder(store.root) }
                }
            OutlineGroup(store.folders, children: \.children) { folder in
                Label(folder.id.libraryTitle, systemImage: "folder")
                    .ghostRow().tag(Location.folder(folder.id))
                    .contextMenu { FolderContextMenu(store: store, url: folder.id) }
            }
            Label("Recently Deleted", systemImage: "trash")
                .ghostRow().tag(Location.deleted)
        }
        .listStyle(.sidebar)
        .ghostList("Library")
        .navigationTitle("Library")
        .navigationSplitViewColumnWidth(ideal: GhostSize.sidebar)
    }
}
