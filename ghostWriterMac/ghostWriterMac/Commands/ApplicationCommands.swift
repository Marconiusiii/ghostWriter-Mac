import SwiftUI

struct ApplicationCommands: Commands {
	let editors: EditorWindowManager
	private var settings: AppSettings { editors.settings }
	static let acknowledgmentsID = "acknowledgments"
	static let supportID = "support"

	@Environment(\.openWindow) private var openWindow

	var body: some Commands {
		CommandGroup(after: .help) {
			Button("Open Welcome Document") { editors.openWelcomeDocument() }
			Button("Markdown Reference") { MarkdownReferenceWindow.show(settings: settings) }
				.keyboardShortcut("4")
			Divider()
			Button("Send Feedback…") {
				guard let draft = FeedbackMailDraft.current, NSWorkspace.shared.open(draft) else {
					let alert = NSAlert()
					alert.messageText = String(localized: "Could not open your email app.")
					alert.informativeText = String(localized: "Send feedback to \(FeedbackMailDraft.recipient).")
					alert.runModal()
					return
				}
			}
		}
		CommandGroup(replacing: .appInfo) {
			Button("About ghostWriter Markdown") {
				AboutPanel.show(settings: settings, openWindow: openWindow)
			}
			Button("Support ghostWriter...") { openWindow(id: Self.supportID) }
		}
	}
}
