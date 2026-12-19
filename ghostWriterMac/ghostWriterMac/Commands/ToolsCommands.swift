import SwiftUI

struct ToolsCommands: DocumentCommands {
	let editors: EditorWindowManager
	@FocusedValue(\.library) var library

	var body: some Commands {
		CommandMenu("Tools") {
			Button("Word Count") {
				if let active { active.present(.wordCount, inRender: editors.renderActive) }
				else if let store, let url = store.selected { store.sheet = .wordCount(url) }
			}
			.disabled(active == nil && store?.selected == nil)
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
