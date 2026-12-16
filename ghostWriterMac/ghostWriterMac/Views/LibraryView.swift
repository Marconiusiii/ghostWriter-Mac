import SwiftUI

struct LibraryView: View {
    let store: DocumentStore
    @State private var initializedFocus = false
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
                    DocumentListView(store: store, initializedFocus: $initializedFocus)
                }
            }
            .frame(minWidth: GhostSize.list)
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: state, initial: true) { _, value in
            guard value == .key else { return }
            if let window = NSApp.keyWindow {
                // SwiftUI installs the toolbar as the window becomes key.
                Task { @MainActor [weak window] in
                    await Task.yield()
                    window?.labelNativeToolbar("Library")
                }
            }
            store.refreshOpenDocuments()
        }
        .onDisappear { initializedFocus = false }
        .toolbar { LibraryToolbar(store: store) }
        .ghostToolbar()
        .frame(minHeight: GhostSize.windowHeight)
    }
}
