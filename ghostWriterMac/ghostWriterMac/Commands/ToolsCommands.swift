import SwiftUI

struct ToolsCommands: DocumentCommands {
	@Environment(\.openWindow) private var openWindow
	let editors: EditorWindowManager
	@FocusedValue(\.library) var library

	var body: some Commands {
		CommandMenu("Tools") {
			Button("Word Count") {
				if let active { active.present(.wordCount, inRender: editors.renderActive) }
				else if let store { store.sheet = store.wordCountSheet }
			}
			.disabled(active == nil && store?.wordCountSheet == nil)
			Button("Document Language…") {
				if let active { active.present(.language, inRender: editors.renderActive) }
				else if let store, let url = store.selectedDocument { store.sheet = .language(url) }
			}
			.disabled(active == nil && store?.selectedDocument == nil)
			Button("Styler") {
				openWindow(id: StylerLibraryView.windowID)
			}
			Divider()
			Button("Set Website Root...") {
				if let file = active?.externalURL {
					editors.settings.websiteRoots.chooseRoot(for: file)
				}
			}
			.disabled(active?.externalURL == nil)
		}
	}
}
