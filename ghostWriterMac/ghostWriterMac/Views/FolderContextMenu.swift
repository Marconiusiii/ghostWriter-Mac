import SwiftUI

struct FolderContextMenu: View {
    let store: DocumentStore
    let url: URL

    var body: some View {
        Button("Open") { store.navigate(.folder(url)) }
        Divider()
        LibraryActions(store: store, url: url)
    }
}
