import SwiftUI

struct PowerPointImportOptionsView: View {
	@Environment(\.dismiss) private var dismiss
	@State private var options: PowerPointImportOptions
	let settings: AppSettings

	init(settings: AppSettings) {
		self.settings = settings
		_options = State(initialValue: settings.powerPointImportOptions)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.row) {
			Text("PowerPoint Options").ghostHeading()
			Toggle("Slide Text", isOn: $options.slideText)
			Toggle("Tables", isOn: $options.tables)
			Toggle("Images", isOn: $options.images)
			Toggle("Speaker Notes", isOn: $options.speakerNotes)
			Toggle("Text Formatting", isOn: $options.textFormatting)
			Toggle("Links", isOn: $options.links)
			Toggle("Hidden Slides", isOn: $options.hiddenSlides)
			DisclosureGroup("Additional Options") {
				VStack(alignment: .leading, spacing: GhostSpace.row) {
					Toggle("Decorative Images", isOn: $options.decorativeImages)
						.disabled(!options.images)
					Toggle("Slide Numbers", isOn: $options.slideNumbers)
					Toggle("Dates", isOn: $options.dates)
					Toggle("Headers and Footers", isOn: $options.footers)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.top, GhostSpace.small)
			}
			.padding(.leading, GhostSpace.row)
			HStack(spacing: GhostSpace.row) {
				Spacer()
				Button("Cancel") { dismiss() }
					.keyboardShortcut(.cancelAction)
					.ghostSecondary()
				Button("Done") {
					settings.powerPointImportOptions = options
					dismiss()
				}
				.keyboardShortcut(.defaultAction)
				.ghostPrimary()
			}
		}
		.toggleStyle(.checkbox)
		.ghostControl()
		.frame(width: GhostSize.settings)
		.ghostSheet(String(localized: "PowerPoint Options"))
		.ghostTheme(settings)
	}
}
