import SwiftUI

struct DocumentLanguageView: View {
	private static let other = "other"
	let save: (String) -> Void
	@Environment(\.dismiss) private var dismiss
	@State private var choice: String
	@State private var custom: String
	@State private var invalid = false

	init(language: String, save: @escaping (String) -> Void) {
		self.save = save
		let other = !language.isEmpty && !DocumentLanguage.commonTags.contains(language)
		_choice = State(initialValue: other ? Self.other : language)
		_custom = State(initialValue: other ? language : "")
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Document Language").ghostHeading()
			Picker("Language", selection: $choice) {
				Text("Automatic (system language)").tag(DocumentLanguage.automatic)
				ForEach(DocumentLanguage.commonTags, id: \.self) { tag in
					Text(verbatim: DocumentLanguage.localizedName(for: tag)).tag(tag)
				}
				Text("Other Language").tag(Self.other)
			}
			.pickerStyle(.menu)
			.ghostControl()
			if choice == Self.other {
				LabeledContent("Language Tag") {
					TextField("Language Tag", text: $custom, prompt: Text("es-MX"))
						.labelsHidden().autocorrectionDisabled().ghostField()
				}
			}
			SheetButtons(action: String(localized: "Save")) {
				guard let tag = choice == Self.other ? DocumentLanguage.customTag(custom) : choice else {
					invalid = true
					return
				}
				save(tag)
				dismiss()
			}
		}
		.ghostSheet(String(localized: "Document Language"), minimumWidth: GhostSize.compactSheet)
		.fixedSize()
		.alert("Invalid Language Tag", isPresented: $invalid) {
			Button("OK") {}
		} message: {
			Text("Enter a language tag such as es-MX or de-CH.")
		}
	}
}
