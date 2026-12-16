import SwiftUI

struct LibrarySettingsView: View {
    @Environment(AppSettings.self) private var settings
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
            VStack(alignment: .leading, spacing: GhostSpace.row) {
                Text("File List Verbosity").ghostHeading()
                ForEach(FileListField.allCases, id: \.self) { field in
                    Toggle(field.rawValue, isOn: Binding(
                        get: { settings.fileListFields.contains(field) },
                        set: { settings.setFileListField(field, visible: $0) }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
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
