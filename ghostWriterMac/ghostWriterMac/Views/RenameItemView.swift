import SwiftUI

struct RenameItemView: View {
    let store: DocumentStore
    let url: URL
    var body: some View {
        NameSheet(title: url.hasDirectoryPath ? "Rename Folder" : "Rename Document",
                  label: "Name", action: "Rename", initial: url.libraryTitle) {
            store.relocate(url, parent: url.deletingLastPathComponent(), name: $0)
        }
    }
}
