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
		// Keep one Find menu and one set of shortcuts across Library, editor and Render.
		CommandGroup(replacing: .textEditing) {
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
					Button("Jump to Selection") { send(#selector(NSResponder.centerSelectionInVisibleArea(_:))) }
						.keyboardShortcut("j")
						.disabled(editors.insertion == nil)
				}
				.disabled(editors.active == nil || editors.active?.sheet != nil ||
							(editors.renderFocused && editors.renderSearch?.web == nil))
			}
			editingTools
		}
	}

	@ViewBuilder private var editingTools: some View {
		@Bindable var options = MarkdownEditingOptions.shared
		Menu("Spelling and Grammar") {
			Button("Show Spelling and Grammar") { send(#selector(NSText.showGuessPanel(_:))) }
				.keyboardShortcut(":")
			Button("Check Document Now") { send(#selector(NSText.checkSpelling(_:))) }
				.keyboardShortcut(";")
			Divider()
			Toggle("Check Spelling While Typing", isOn: $options.spelling)
			Toggle("Check Grammar With Spelling", isOn: $options.grammar)
			Toggle("Correct Spelling Automatically", isOn: $options.correction)
		}
		.disabled(editors.insertion == nil)
		Toggle("Text Replacement", isOn: $options.replacement)
			.disabled(editors.insertion == nil)
		Menu("Transformations") {
			Button("Make Uppercase") { send(#selector(NSResponder.uppercaseWord(_:))) }
			Button("Make Lowercase") { send(#selector(NSResponder.lowercaseWord(_:))) }
			Button("Capitalize") { send(#selector(NSResponder.capitalizeWord(_:))) }
		}
		.disabled(editors.insertion == nil)
		Menu("Speech") {
			Button("Start Speaking") { send(#selector(NSTextView.startSpeaking(_:))) }
			Button("Stop Speaking") { send(#selector(NSTextView.stopSpeaking(_:))) }
		}
		.disabled(editors.insertion == nil)
	}

	private func send(_ action: Selector) {
		guard editors.insertion != nil, let text = editors.active?.markdownEditor,
			NSApp.keyWindow?.firstResponder === text else { return }
		NSApp.sendAction(action, to: nil, from: nil)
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
