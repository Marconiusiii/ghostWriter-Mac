import SwiftUI

struct ContentView: View {
    @Bindable var store: DocumentStore

    var body: some View {
        LibraryView(store: store)
            .task { await store.restorePreferredLibrary() }
            .disabled(store.working || store.disconnected)
            .focusedSceneValue(\.library, store)
            .sheet(item: $store.sheet, onDismiss: { store.sheetDismissed() }) { sheet in
                Group {
                    switch sheet {
                    case .document(let parent): NewDocumentView(store: store, parent: parent)
                    case .folder(let parent): NewFolderView(store: store, parent: parent)
                    case .rename(let url): RenameItemView(store: store, url: url)
                    case .move(let url): MoveLibraryItemView(store: store, url: url)
                    case .wordCount(let url): DocumentCountView(store: store, url: url)
                    case .export(let url): ExportSheet(store: store, url: url)
                    }
                }
                .libraryFailure(store, inSheet: true)
            }
            .alert("Delete Permanently?", isPresented: Binding(
                get: { store.permanentDeletion != nil },
                set: { if !$0 { store.permanentDeletion = nil } }
            ), presenting: store.permanentDeletion) { url in
                Button("Cancel", role: .cancel) {}
                Button("Delete Permanently", role: .destructive) { store.purge(url) }
            } message: { url in
                if url.hasDirectoryPath {
                    Text("This permanently deletes \(url.lastPathComponent) and its contents.")
                } else {
                    Text("This permanently deletes \(url.lastPathComponent).")
                }
            }
            .libraryFailure(store, inSheet: false)
    }
}

private extension View {
    func libraryFailure(_ store: DocumentStore, inSheet: Bool) -> some View {
        alert("Library", isPresented: Binding(
            get: { store.failure != nil && (store.sheet != nil) == inSheet },
            set: { if !$0 { store.failure = nil } }
        )) {
            Button("OK") { store.failure = nil }
        } message: {
            Text(store.failure ?? "")
        }
    }
}
