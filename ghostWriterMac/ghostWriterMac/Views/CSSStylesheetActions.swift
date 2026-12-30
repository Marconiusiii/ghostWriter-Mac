import SwiftUI

struct CSSStylesheetCommands {
	let startImport: () -> Void
	var setDefault: (() -> Void)?
	var rename: (() -> Void)?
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
		if let rename = commands.rename { Button("Rename…", action: rename) }
		if let reveal = commands.reveal { Button("Show in Finder", action: reveal) }
		if let remove = commands.remove { Button("Remove from Styler…", action: remove) }
	}
}

struct RenameCSSStylesheetSheet: View {
	let entry: DocumentStyle.Entry
	@Environment(AppSettings.self) private var settings
	@Environment(\.dismiss) private var dismiss
	@State private var name: String
	@State private var failure: String?

	init(entry: DocumentStyle.Entry) {
		self.entry = entry
		_name = State(initialValue: entry.name)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Rename CSS Stylesheet").ghostHeading()
			LabeledContent("Stylesheet Name") {
				TextField("Stylesheet Name", text: $name).labelsHidden().ghostField()
			}
			if let failure { Text(verbatim: failure) }
			HStack(spacing: GhostSpace.row) {
				Spacer()
				Button("Cancel") { dismiss() }.ghostSecondary().keyboardShortcut(.cancelAction)
				Button("Rename") {
					do {
						try settings.renameStylesheet(entry.id, to: name)
						dismiss()
					} catch { failure = error.localizedDescription }
				}
				.ghostPrimary()
				.keyboardShortcut(.defaultAction)
			}
		}
		.frame(width: GhostSize.settings, alignment: .leading)
		.fixedSize(horizontal: false, vertical: true)
		.ghostSheet("Rename CSS Stylesheet")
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
		.ghostSheet("Remove from Styler")
	}
}
