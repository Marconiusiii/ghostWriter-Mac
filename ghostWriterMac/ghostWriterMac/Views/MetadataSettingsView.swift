import SwiftUI

struct MetadataSettingsView: View {
	@Environment(AppSettings.self) private var settings

	var body: some View {
		@Bindable var settings = settings
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Picker("Preferred Braille Code", selection: $settings.eBrailleGrade) {
				ForEach(BrailleGrade.allCases) { grade in
					Text(grade.displayName).tag(grade)
				}
			}
			.pickerStyle(.menu)
			.tint(GhostPalette.accent)

			VStack(alignment: .leading, spacing: GhostSpace.row) {
				Text("Publication").ghostHeading()
				Form {
					field("Author", text: $settings.eBrailleCreator)
					field("Produced By", text: $settings.eBrailleTranscriber)
					field("Copyright Date", text: $settings.eBrailleCopyrightDate)
					Toggle("Complete Document", isOn: $settings.eBrailleIsCompleteDocument)
						.toggleStyle(.checkbox)
				}
				.formStyle(.columns)
			}

			VStack(alignment: .leading, spacing: GhostSpace.row) {
				Text("Additional Metadata").ghostHeading()
				Form {
					field("Source Work", text: $settings.eBrailleSource)
					field("Publisher", text: $settings.eBraillePublisher)
					field("Rights", text: $settings.eBrailleRights)
					field("Subject", text: $settings.eBrailleSubject)
					LabeledContent("Description") {
						TextField("Description", text: $settings.eBrailleDescription, prompt: Text(""), axis: .vertical)
							.labelsHidden()
							.lineLimit(1...4)
							.ghostField()
					}
					field("Education Level", text: $settings.eBrailleEducationLevel)
				}
				.formStyle(.columns)
			}
		}
		.ghostSettingsPane("eBraille")
	}

	private func field(_ label: LocalizedStringKey, text: Binding<String>) -> some View {
		LabeledContent(label) {
			TextField(label, text: text, prompt: Text(""))
				.labelsHidden()
				.ghostField()
		}
	}
}
