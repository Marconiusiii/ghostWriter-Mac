import SwiftUI

struct DocumentContextMenu: View {
    let store: DocumentStore
    let url: URL

    var body: some View {
        Button("Open") { store.select(url) }
        Divider()
        LibraryActions(store: store, url: url)
    }
}
