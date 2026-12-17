import SwiftUI

struct LibrarySettingsView: View {
    @Bindable var store: DocumentStore
    @State private var choosingStorage = false

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Picker("Document storage", selection: Binding(
                get: { store.storage.cloud },
                set: { if $0 != store.storage.cloud { choosingStorage = true } }
            )) {
                Text("On My Mac").tag(false)
                Text("iCloud Drive").tag(true)
            }
            .pickerStyle(.radioGroup)
            if store.working { ProgressView("Updating Library") }
            if let message = store.storageStatus {
                Text(message).fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabled(store.working)
        .ghostSettingsPane("Library")
        .sheet(isPresented: $choosingStorage) { ICloudMigrationView(store: store) }
    }
}
