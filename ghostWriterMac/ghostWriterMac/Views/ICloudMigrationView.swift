import SwiftUI

struct ICloudMigrationView: View {
    let store: DocumentStore
    @State private var copy = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let target = store.storage.cloud ? "On My Mac" : "iCloud Drive"
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Switch to \(target)").ghostHeading()
            if !store.sessions.isEmpty {
                Text("Switching libraries saves and closes all open documents.")
            }
            Toggle("Copy current documents and images to \(target)", isOn: $copy).ghostControl().disabled(store.disconnected)
            if copy {
                Text("Copies go into a new folder. Originals and Recently Deleted stay in \(store.storage.name).")
                    .fixedSize(horizontal: false, vertical: true)
            }
            SheetButtons(action: "Switch Library") {
                let cloud = !store.storage.cloud
                dismiss()
                Task { await store.switchLibrary(cloud: cloud, copy: copy) }
            }
        }
        .ghostSheet("Switch Library")
    }
}
