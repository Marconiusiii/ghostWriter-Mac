import SwiftUI

struct WindowCommands: Commands {
	@Environment(\.openWindow) private var openWindow
	@FocusedValue(\.library) private var library

	var body: some Commands {
		CommandGroup(replacing: .singleWindowList) {
			Button("Show Library") { openWindow(id: "library") }
				.keyboardShortcut("1")
		}
		CommandGroup(after: .newItem) {
			if let library, library.location != .deleted {
				if let url = library.selectedDocument {
					Button("Open in New Window") { library.open(url, in: .windows) }
						.disabled(library.sheet != nil)
					Button("Open in New Tab") { library.open(url, in: .tabs) }
						.disabled(library.sheet != nil)
				}
			}
		}
	}
}
