import SwiftUI

struct LibraryView: View {
    let store: DocumentStore
    @FocusState private var documentsFocused: Bool
    @Environment(\.controlActiveState) private var state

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
                    DocumentListView(store: store, focused: $documentsFocused)
                }
            }
            .frame(minWidth: GhostSize.list)
        }
        .navigationSplitViewStyle(.balanced)
        .defaultFocus($documentsFocused, true)
        .onChange(of: state, initial: true) { _, value in
            guard value == .key else { return }
            NSApp.keyWindow?.labelNativeToolbar("Library Toolbar")
            store.refreshOpenDocuments()
        }
        .toolbar { LibraryToolbar(store: store) }
        .ghostToolbar()
        .frame(minHeight: GhostSize.windowHeight)
    }
}
