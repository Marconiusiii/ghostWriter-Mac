import SwiftUI

struct MoveLibraryItemView: View {
    let store: DocumentStore
    let url: URL
    @State private var destination: URL?
    @State private var position = ""

    private var options: [URL] {
        store.directories.filter { !$0.pathComponents.starts(with: url.pathComponents) }
    }

    var body: some View {
        let order = destination.flatMap { store.order(for: url, destination: $0) }
        let number = Int(position)
        let valid = order.map { order in number.map { (1...order.count).contains($0) } ?? false } ?? true
        let changed = destination?.path != url.deletingLastPathComponent().path ||
            (order != nil && order?.current.map { $0 + 1 } != number)
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Move \(url.libraryTitle)").ghostHeading()
            Picker("Folder", selection: $destination) {
                Text("Choose Folder").tag(nil as URL?)
                ForEach(options, id: \.self) { folder in
                    Text(verbatim: store.folderName(folder)).tag(Optional(folder))
                }
            }
            .ghostControl()
            if let order {
                HStack {
                    LabeledContent("Position") {
                        TextField("Position", text: $position)
                            .ghostField()
                            .frame(maxWidth: 100)
                    }
                    Text("of \(order.count)")
                }
                if !valid {
                    Text(order.count == 1 ? "Enter 1." : "Enter a number from 1 to \(order.count).")
                }
            }
            SheetButtons(action: "Move", enabled: destination != nil && valid && changed) {
                if let destination {
                    store.moveItem(url, into: destination, position: order == nil ? nil : number)
                }
            }
        }
        .ghostSheet("Move To")
        .onAppear { destination = options.first { $0.path == url.deletingLastPathComponent().path } }
        .onChange(of: destination) { _, folder in
            if let folder, let order = store.order(for: url, destination: folder) {
                position = String(order.current.map { $0 + 1 } ?? order.count)
            } else {
                position = ""
            }
        }
    }
}
