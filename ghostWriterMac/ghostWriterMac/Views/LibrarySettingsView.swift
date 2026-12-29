import SwiftUI

struct LibrarySettingsView: View {
	@Environment(AppSettings.self) private var settings
	@Bindable var store: DocumentStore
	@State private var choosingStorage = false

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Picker("Document Storage", selection: Binding(
				get: { store.storage.cloud },
				set: { if $0 != store.storage.cloud { choosingStorage = true } }
			)) {
				Text("On My Mac").tag(false)
				Text("iCloud Drive").tag(true)
			}
			.pickerStyle(.menu)
			if store.working { ProgressView("Updating Library") }
			if let message = store.storageStatus {
				Text(message).fixedSize(horizontal: false, vertical: true)
			}
			VStack(alignment: .leading, spacing: GhostSpace.row) {
				Text("Sidebar").ghostHeading()
				ForEach(LibrarySidebarItem.allCases, id: \.self) { item in
					Toggle(item.label, isOn: Binding(
						get: { settings.sidebarItems.contains(item) },
						set: { store.setSidebarItem(item, visible: $0, settings: settings) }
					))
					.toggleStyle(.checkbox)
				}
			}
		}
		.disabled(store.working)
		.ghostSettingsPane("Library")
		.sheet(isPresented: $choosingStorage) { ICloudMigrationView(store: store) }
	}
}
