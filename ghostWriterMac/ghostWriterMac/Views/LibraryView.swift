import SwiftUI

struct LibraryView: View {
    let store: DocumentStore

    var body: some View {
        NavigationSplitView {
            LibrarySidebar(store: store)
        } content: {
            Group {
                if store.location == .deleted {
                    RecentlyDeletedView(store: store)
                } else {
                    DocumentListView(store: store)
                }
            }
            .navigationSplitViewColumnWidth(ideal: GhostSize.list)
        } detail: {
            Group {
                if store.location == .deleted {
                    DeletedItemDetail(store: store)
                } else {
                    EditorView(store: store)
                }
            }
            .frame(minWidth: GhostSize.editor)
            .navigationTitle(store.selected?.libraryTitle ?? "ghostWriter Markdown")
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar { LibraryToolbar(store: store) }
        .ghostToolbar()
        .frame(minHeight: GhostSize.windowHeight)
    }
}
