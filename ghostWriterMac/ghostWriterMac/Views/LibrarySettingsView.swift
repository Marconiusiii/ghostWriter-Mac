import SwiftUI

struct LibrarySettingsView: View {
	@Environment(AppSettings.self) private var settings
	@Bindable var store: DocumentStore
	@State private var choosingStorage = false

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Toggle("Enable iCloud Drive", isOn: Binding(
				get: { store.cloudStorage != nil },
				set: { enabled in
					if enabled { Task { await store.enableCloud() } }
					else if store.cloudSessions.isEmpty { Task { await store.disableCloud() } }
					else { choosingStorage = true }
				}
			))
			.toggleStyle(.checkbox)
			if store.cloudStorage != nil {
				Picker("Default Document Location", selection: Binding(
					get: { store.storage.cloud },
					set: { cloud in Task { await store.setDefaultCloud(cloud) } }
				)) {
					Text("On My Mac").tag(false)
					Text("iCloud Drive").tag(true)
				}
				.pickerStyle(.menu)
			}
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
		.sheet(isPresented: $choosingStorage) { DisconnectCloudView(store: store) }
	}
}
