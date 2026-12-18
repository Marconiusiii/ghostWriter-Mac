import SwiftUI

struct GeneralSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Picker("Open Documents In", selection: $settings.documentOpening) {
            Text("New Windows").tag(DocumentOpeningPreference.windows)
            Text("Tabs").tag(DocumentOpeningPreference.tabs)
        }
        .pickerStyle(.menu)
        .ghostSettingsPane("General")
    }
}
