import SwiftUI

struct DocumentListView: View {
    @Bindable var store: DocumentStore

    var body: some View {
        List(store.visible, id: \.self, selection: Binding<URL?>(get: { store.selected }, set: store.select)) { url in
            VStack(alignment: .leading, spacing: GhostSpace.small) {
                Text(verbatim: url.libraryTitle)
                if store.location == .all {
                    Text(verbatim: store.folderName(url.deletingLastPathComponent()))
                        .font(GhostType.detail)
                        .foregroundStyle(store.selected == url ? AnyShapeStyle(.primary) : AnyShapeStyle(GhostPalette.secondary))
                }
            }
            .ghostRow()
            .contextMenu { DocumentContextMenu(store: store, url: url) }
        }
        .listStyle(.inset)
        .ghostList("Documents")
        .safeAreaInset(edge: .top, spacing: 0) {
            TextField("Search Documents", text: $store.search)
                .ghostField()
                .padding(GhostSpace.row)
                .background(GhostPalette.panel)
        }
        .navigationTitle(store.location == .all ? "All Documents" : store.folderName(store.directory))
    }
}

extension DocumentStore {
    func folderName(_ url: URL) -> String {
        url.path == root.path ? "On My Mac" : DocumentStorageKey.key(for: url, relativeTo: root)
    }
}
