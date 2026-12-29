import SwiftUI

struct ApplicationCommands: Commands {
	let settings: AppSettings
	static let acknowledgmentsID = "acknowledgments"
	static let supportID = "support"

	@Environment(\.openWindow) private var openWindow

	var body: some Commands {
		CommandGroup(after: .help) {
			Button("Markdown Reference") { MarkdownReferenceWindow.show(settings: settings) }
				.keyboardShortcut("4")
		}
		CommandGroup(replacing: .appInfo) {
			Button("About ghostWriter Markdown") {
				AboutPanel.show(settings: settings, openWindow: openWindow)
			}
			Button("Support ghostWriter...") { openWindow(id: Self.supportID) }
		}
	}
}
