import SwiftUI

struct NewFolderView: View {
    let store: DocumentStore
    let parent: URL
    var body: some View {
        NameSheet(title: "New Folder", label: "Folder Name", action: "Create") {
            store.create($0, parent: parent, folder: true)
        }
    }
}
