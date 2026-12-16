import SwiftUI

struct RecentlyDeletedView: View {
    @Bindable var store: DocumentStore

    var body: some View {
        List(store.deleted, id: \.self, selection: $store.trashSelection) { url in
            Label(url.libraryTitle, systemImage: url.hasDirectoryPath ? "folder" : "doc.text")
                .ghostRow()
                .contextMenu { TrashActions(store: store, url: url) }
        }
        .ghostList("Recently Deleted")
        .navigationTitle("Recently Deleted")
    }
}

struct DeletedItemDetail: View {
    let store: DocumentStore
    var body: some View {
        VStack(spacing: GhostSpace.section) {
            if let url = store.trashSelection {
                Text(verbatim: url.libraryTitle).ghostHeading()
                Button("Restore") { store.restore(url) }.ghostPrimary()
                Button("Delete Permanently...", role: .destructive) { store.permanentDeletion = url }
                    .buttonStyle(.bordered)
            } else {
                ContentUnavailableView("No Item Selected", systemImage: "trash")
            }
        }
        .ghostPage()
    }
}
