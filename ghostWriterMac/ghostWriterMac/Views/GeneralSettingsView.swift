import SwiftUI

struct GeneralSettingsView: View {
	@Environment(AppSettings.self) private var settings

	var body: some View {
		@Bindable var settings = settings
		VStack(alignment: .leading, spacing: GhostSpace.row) {
			Picker("Open Documents In", selection: $settings.documentOpening) {
				Text("New Windows").tag(DocumentOpeningPreference.windows)
				Text("Tabs").tag(DocumentOpeningPreference.tabs)
			}
			Picker("Save New Documents To", selection: $settings.newDocumentDestination) {
				Text("Ask Where to Save").tag(NewDocumentDestination.ask)
				Text("ghostWriter Library").tag(NewDocumentDestination.library)
			}
		}
		.pickerStyle(.menu)
		.ghostSettingsPane("General")
	}
}
