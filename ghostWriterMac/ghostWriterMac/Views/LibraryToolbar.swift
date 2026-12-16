import SwiftUI

struct LibraryToolbar: ToolbarContent {
    let store: DocumentStore

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("New Document", systemImage: "square.and.pencil") {
                store.sheet = .document(store.directory)
            }
            .ghostToolbarAction()
        }
        ToolbarItem(placement: .primaryAction) {
            Button("New Folder", systemImage: "folder.badge.plus") {
                store.sheet = .folder(store.directory)
            }
            .ghostToolbarAction()
        }
    }
}
