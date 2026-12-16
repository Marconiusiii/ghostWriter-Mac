import SwiftUI

struct MoveLibraryItemView: View {
    let store: DocumentStore
    let url: URL
    @State private var destination: URL?

    private var options: [URL] {
        store.directories.filter { !$0.pathComponents.starts(with: url.pathComponents) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Move \(url.libraryTitle)").ghostHeading()
            Picker("Destination", selection: $destination) {
                Text("Choose Folder").tag(nil as URL?)
                ForEach(options, id: \.self) { folder in
                    Text(verbatim: store.folderName(folder)).tag(Optional(folder))
                }
            }
            .ghostControl()
            SheetButtons(action: "Move", enabled: destination != nil &&
                         destination?.path != url.deletingLastPathComponent().path) {
                if let destination { store.relocate(url, parent: destination, name: url.libraryTitle) }
            }
        }
        .ghostSheet("Move To")
        .onAppear { destination = options.first { $0.path == url.deletingLastPathComponent().path } }
    }
}
