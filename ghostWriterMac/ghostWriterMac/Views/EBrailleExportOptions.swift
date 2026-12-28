import SwiftUI

struct EBrailleExportOptions: View {
	@Binding var metadata: EBrailleMetadata

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.row) {
			Picker("Braille Code", selection: $metadata.grade) {
				ForEach(BrailleGrade.allCases) { grade in
					Text(grade.displayName).tag(grade)
				}
			}
			.pickerStyle(.menu)
			.ghostControl()

			Text("Publication").ghostHeading()
			Form {
				field("Author", text: $metadata.creator)
				field("Produced By", text: $metadata.transcriber)
				field("Copyright Date", text: $metadata.copyrightYear)
				Toggle("Complete Document", isOn: $metadata.isCompleteTranscription)
					.toggleStyle(.checkbox)
			}
			.formStyle(.columns)

			if let message = metadata.validationMessage {
				Text(verbatim: message)
					.fixedSize(horizontal: false, vertical: true)
			}

			DisclosureGroup("Additional Metadata") {
				Form {
					field("Source Work", text: $metadata.source)
					field("Publisher", text: $metadata.publisher)
					field("Rights", text: $metadata.rights)
					field("Subject", text: $metadata.subject)
					LabeledContent("Description") {
						TextField("Description", text: $metadata.descriptionText, prompt: Text(""), axis: .vertical)
							.labelsHidden()
							.lineLimit(1...4)
							.ghostField()
					}
					field("Education Level", text: $metadata.educationLevel)
				}
				.formStyle(.columns)
			}
		}
		.frame(minWidth: GhostSize.settings, alignment: .leading)
		.ghostControl()
	}

	private func field(_ label: LocalizedStringKey, text: Binding<String>) -> some View {
		LabeledContent(label) {
			TextField(label, text: text, prompt: Text(""))
				.labelsHidden()
				.ghostField()
		}
	}
}
