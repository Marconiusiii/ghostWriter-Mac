import SwiftUI

struct ToolsCommands: DocumentCommands {
	@Environment(\.openWindow) private var openWindow
	let editors: EditorWindowManager
	@FocusedValue(\.library) var library

	var body: some Commands {
		CommandMenu("Tools") {
			Button("Word Count") {
				if let active { active.present(.wordCount, inRender: editors.renderActive) }
				else if let store, let url = store.selected { store.sheet = .wordCount(url) }
			}
			.disabled(active == nil && store?.selected == nil)
			Button("PowerPoint Style Designer") {
				openWindow(id: PowerPointStyleDesigner.windowID)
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
