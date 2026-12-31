import SwiftUI

struct AccessibilitySettingsView: View {
	@Environment(AppSettings.self) private var settings

	var body: some View {
		@Bindable var settings = settings
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			VStack(alignment: .leading, spacing: GhostSpace.row) {
				Text("Text Size").ghostHeading()
				zoomPicker("Editor Text Zoom", selection: $settings.zoom)
				zoomPicker("Render Text Zoom", selection: $settings.renderZoom)
			}
			VStack(alignment: .leading, spacing: GhostSpace.row) {
				Text("VoiceOver").ghostHeading()
				Picker("Editor Verbosity", selection: $settings.editorVerbosity) {
					ForEach(EditorVerbosity.allCases, id: \.self) { level in
						Text(NSLocalizedString(level == .light ? "editorVerbosity.light" : level.rawValue, value: level.rawValue, comment: "Editor verbosity")).tag(level)
					}
				}
				.pickerStyle(.menu)
				.tint(GhostPalette.accent)
				DisclosureGroup("File List Verbosity") {
					VStack(alignment: .leading, spacing: GhostSpace.row) {
						ForEach(FileListField.allCases, id: \.self) { field in
							Toggle(NSLocalizedString(field.rawValue, comment: ""), isOn: Binding(
								get: { settings.fileListFields.contains(field) },
								set: { settings.setFileListField(field, visible: $0) }
							))
							.toggleStyle(.checkbox)
						}
					}
					.frame(maxWidth: .infinity, alignment: .leading)
				}
			}
		}
		.ghostSettingsPane("Accessibility")
	}

	private func zoomPicker(_ title: LocalizedStringKey, selection: Binding<Int>) -> some View {
		Picker(title, selection: selection) {
			ForEach(TextZoom.levels, id: \.self) { value in
				Text("\(value)%").tag(value)
			}
		}
		.pickerStyle(.menu)
		.tint(GhostPalette.accent)
	}
}
