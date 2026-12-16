import SwiftUI

struct DocumentListView: View {
    @Bindable var store: DocumentStore

    var body: some View {
        List(store.visible, id: \.self, selection: Binding<URL?>(get: { store.selected }, set: store.select)) { url in
            VStack(alignment: .leading, spacing: GhostSpace.small) {
                Text(verbatim: url.libraryTitle)
                if store.remoteOnly.contains(url) {
                    Text("In iCloud").font(GhostType.detail)
                }
                if store.location == .all {
                    Text(verbatim: store.folderName(url.deletingLastPathComponent()))
                        .font(GhostType.detail)
                        .foregroundStyle(store.selected == url ? AnyShapeStyle(.primary) : AnyShapeStyle(GhostPalette.secondary))
                }
            }
            .ghostRow()
        }
        .contextMenu(forSelectionType: URL.self) { urls in
            if let url = urls.first { DocumentContextMenu(store: store, url: url) }
        } primaryAction: { urls in
            if let url = urls.first { store.open(url) }
        }
        .onKeyPress(keys: [.downArrow], phases: .down) { press in
            guard press.modifiers.contains(.command),
                  press.modifiers.intersection([.option, .control, .shift]).isEmpty,
                  let url = store.selected else { return .ignored }
            store.open(url)
            return .handled
        }
        .listStyle(.inset)
        .ghostList("Documents")
        .safeAreaInset(edge: .top, spacing: 0) {
            TextField("Search Documents", text: $store.search)
                .ghostField()
                .padding(GhostSpace.row)
                .background(GhostPalette.panel)
        }
        .navigationTitle("Library")
        .navigationSubtitle(store.location == .all ? "All Documents" : store.folderName(store.directory))
    }
}

extension DocumentStore {
    func folderName(_ url: URL) -> String {
        url.path == root.path ? storage.name : DocumentStorageKey.key(for: url, relativeTo: root)
    }
}
