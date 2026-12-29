import SwiftUI

private struct LibraryMoveHereKey: FocusedValueKey {
	typealias Value = () -> Void
}

private struct LibrarySearchKey: FocusedValueKey {
	typealias Value = () -> Void
}

extension FocusedValues {
	var libraryMoveHere: (() -> Void)? {
		get { self[LibraryMoveHereKey.self] }
		set { self[LibraryMoveHereKey.self] = newValue }
	}

	var searchLibrary: (() -> Void)? {
		get { self[LibrarySearchKey.self] }
		set { self[LibrarySearchKey.self] = newValue }
	}
}

struct EditorCommands: Commands {
	@FocusedValue(\.searchLibrary) private var searchLibrary
	@FocusedValue(\.libraryBrowser) private var browser
	@FocusedValue(\.libraryMoveHere) private var moveHere
	let editors: EditorWindowManager

	var body: some Commands {
		CommandGroup(after: .pasteboard) {
			if let browser, let moveHere, browser.sheet == nil, !browser.working, !browser.disconnected {
				Button("Move Here", action: moveHere)
				.keyboardShortcut("v", modifiers: [.command, .option])
				.disabled(!browser.clipboard.hasFiles)
			}
		}
		CommandGroup(after: .textEditing) {
			ForEach(InsertionChoice.indentation) { choice in
				Button(choice.title) { editors.insertion?.perform(choice) }
					.keyboardShortcut(choice.shortcut)
					.disabled(editors.insertion == nil)
			}
			Divider()
			if let searchLibrary, editors.active == nil {
				Button("Search Documents", action: searchLibrary).keyboardShortcut("f")
			} else {
				Menu("Find") {
					Button("Find...") { find(.showFindInterface) }.keyboardShortcut("f")
					Button("Find and Replace...") { find(.showReplaceInterface) }
						.keyboardShortcut("f", modifiers: [.command, .option])
						.disabled(editors.renderFocused)
					Button("Find Next") { find(.nextMatch) }.keyboardShortcut("g")
					Button("Find Previous") { find(.previousMatch) }
						.keyboardShortcut("g", modifiers: [.command, .shift])
					Button("Use Selection for Find") { find(.setSearchString) }
						.keyboardShortcut("e", modifiers: [.command, .control])
				}
				.disabled(editors.active == nil || editors.active?.sheet != nil ||
							(editors.renderFocused && editors.renderSearch?.web == nil))
			}
		}
	}

	private func find(_ action: NSTextFinder.Action) {
		if editors.renderFocused {
			editors.renderSearch?.find(action)
			return
		}
		let item = NSMenuItem()
		item.tag = Int(action.rawValue)
		NSApp.sendAction(#selector(NSTextView.performTextFinderAction(_:)), to: nil, from: item)
	}
}
