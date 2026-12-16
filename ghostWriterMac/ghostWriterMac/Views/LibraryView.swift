import SwiftUI

struct LibraryView: View {
    let store: DocumentStore

    var body: some View {
        NavigationSplitView {
            LibrarySidebar(store: store)
        } detail: {
            Group {
                if store.location == .deleted {
                    RecentlyDeletedView(store: store)
                        .safeAreaInset(edge: .bottom) {
                            if let url = store.trashSelection {
                                HStack(spacing: GhostSpace.row) {
                                    Button("Restore") { store.restore(url) }.ghostPrimary()
                                    Button("Delete Permanently...", role: .destructive) {
                                        store.permanentDeletion = url
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(GhostSpace.row)
                                .frame(maxWidth: .infinity)
                                .background(GhostPalette.panel)
                            }
                        }
                } else {
                    DocumentListView(store: store)
                }
            }
            .frame(minWidth: GhostSize.list)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar { LibraryToolbar(store: store) }
        .ghostToolbar()
        .frame(minHeight: GhostSize.windowHeight)
    }
}
