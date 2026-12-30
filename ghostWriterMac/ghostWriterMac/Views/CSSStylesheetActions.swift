import SwiftUI

struct CSSStylesheetCommands {
	let startImport: () -> Void
	var setDefault: (() -> Void)?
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
		if let reveal = commands.reveal { Button("Show in Finder", action: reveal) }
		if let remove = commands.remove { Button("Remove from Styler…", action: remove) }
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
