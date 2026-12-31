import SwiftUI

struct CSSStylesheetCommands {
	let startImport: () -> Void
	var setDefault: (() -> Void)?
	var editDetails: (() -> Void)?
	var reveal: (() -> Void)?
	var remove: (() -> Void)?
}

extension FocusedValues {
	@Entry var cssStylesheets: CSSStylesheetCommands?
}

struct CSSStylesheetActions: View {
	let commands: CSSStylesheetCommands

	var body: some View {
		if let use = commands.setDefault { Button("Set as Default", action: use) }
		if let editDetails = commands.editDetails { Button("Edit Details…", action: editDetails) }
		if let reveal = commands.reveal { Button("Show in Finder", action: reveal) }
		if let remove = commands.remove { Button("Remove from Styler…", action: remove) }
	}
}

struct CSSStylesheetDetailsSheet: View {
	@State var draft: CustomStylesheet.Draft
	let saved: (DocumentStyle.Key) -> Void
	@Environment(AppSettings.self) private var settings
	@Environment(\.dismiss) private var dismiss
	@State private var failure: String?

	var body: some View {
		let title = draft.importing ? String(localized: "Import Stylesheet") : String(localized: "Edit Details")
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text(title).ghostHeading()
			LabeledContent("Name") {
				TextField("Name", text: $draft.name).labelsHidden().ghostField()
			}
			LabeledContent("Description (optional)") {
				TextField("Description (optional)", text: $draft.description, axis: .vertical)
					.labelsHidden()
					.lineLimit(3...6)
					.ghostField()
			}
			if let failure { Text(verbatim: failure) }
			HStack(spacing: GhostSpace.row) {
				Spacer()
				Button("Cancel", role: .cancel) { dismiss() }.ghostSecondary().keyboardShortcut(.cancelAction)
				Button(draft.importing ? "Import" : "Save") {
					do {
						saved(try settings.saveStylesheet(draft))
						dismiss()
					} catch { failure = error.localizedDescription }
				}
				.ghostPrimary()
				.keyboardShortcut(.defaultAction)
			}
		}
		.frame(width: GhostSize.settings, alignment: .leading)
		.fixedSize(horizontal: false, vertical: true)
		.ghostSheet(title)
	}
}

struct RemoveCSSStylesheetSheet: View {
	let entry: DocumentStyle.Entry
	let isDefault: Bool
	let remove: () -> Void
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Remove from Styler").ghostHeading()
			Text("Remove “\(entry.name)” from Styler? The original file will stay in Finder.")
			if isDefault { Text("ghostWriter will become the default document style.") }
			HStack(spacing: GhostSpace.row) {
				Spacer()
				Button("Cancel", role: .cancel) { dismiss() }.ghostPrimary().keyboardShortcut(.defaultAction)
				Button("Remove from Styler", role: .destructive) {
					remove()
					dismiss()
				}
				.buttonStyle(.bordered)
			}
		}
		.frame(width: GhostSize.settings, alignment: .leading)
		.fixedSize(horizontal: false, vertical: true)
		.onExitCommand { dismiss() }
		.ghostSheet(String(localized: "Remove from Styler"))
	}
}
