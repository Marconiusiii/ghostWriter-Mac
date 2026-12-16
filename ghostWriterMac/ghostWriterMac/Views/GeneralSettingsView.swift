import SwiftUI

struct GeneralSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Picker("Open documents in", selection: $settings.documentOpening) {
            Text("New windows").tag(DocumentOpeningPreference.windows)
            Text("Tabs").tag(DocumentOpeningPreference.tabs)
        }
        .pickerStyle(.radioGroup)
        .ghostSettingsPane("General")
    }
}
