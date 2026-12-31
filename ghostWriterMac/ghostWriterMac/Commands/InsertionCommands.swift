import SwiftUI

// A single set of actions for the menu bar, toolbar and text view.
struct InsertionChoice: Identifiable {
	enum Action {
		case edit(MarkdownInsertionCommand)
		case sheet(EditorSheet)
	}
	let title: String
	let action: Action
	let shortcut: KeyboardShortcut?
	var id: String { title }

	init(_ title: String, _ action: Action, _ shortcut: KeyboardShortcut? = nil) {
		self.title = title
		self.action = action
		self.shortcut = shortcut
	}

	// Match the same shortcuts shown in the menus. Sheet commands still use the menu.
	static func directEdit(character: Character, modifiers: NSEvent.ModifierFlags) -> InsertionChoice? {
		guard modifiers == .command || modifiers == [.command, .option] else { return nil }
		let flags: EventModifiers = modifiers == .command ? .command : [.command, .option]
		return (indentation + InsertionSection.sections.flatMap(\.choices)).first { choice in
			guard case .edit = choice.action, let shortcut = choice.shortcut else { return false }
			return shortcut.key.character == character && shortcut.modifiers == flags
		}
	}

	static let indentation: [InsertionChoice] = [
		.init(String(localized: "Indent"), .edit(.indent), KeyboardShortcut("]")),
		.init(String(localized: "Outdent"), .edit(.outdent), KeyboardShortcut("["))
	]
}

struct InsertionSection: Identifiable {
	let title: String
	let choices: [InsertionChoice]
	var id: String { title.isEmpty ? choices.first?.id ?? title : title }

	static let emphasis: [InsertionChoice] = [
		.init(String(localized: "Bold"), .edit(.bold), KeyboardShortcut("b")),
		.init(String(localized: "Italic"), .edit(.italic), KeyboardShortcut("i")),
		.init(String(localized: "Strikethrough"), .edit(.strikethrough))
	]
	static let sections: [InsertionSection] = [
		.init(title: String(localized: "Headings"), choices: (1...6).map { level in
			InsertionChoice(String(localized: "Heading \(level)"), .edit(.heading(level: level)),
							KeyboardShortcut(KeyEquivalent(Character(String(level))), modifiers: [.command, .option]))
		}),
		.init(title: "", choices: [
			.init(String(localized: "Link..."), .sheet(.link), KeyboardShortcut("k"))
		]),
		.init(title: String(localized: "Emphasis"), choices: emphasis),
		.init(title: String(localized: "Code"), choices: [
			.init(String(localized: "Inline Code"), .edit(.inlineCode)),
			.init(String(localized: "Code Block"), .edit(.codeBlock))
		]),
		.init(title: String(localized: "Lists"), choices: [
			.init(String(localized: "Bulleted List"), .edit(.bulletedList)),
			.init(String(localized: "Numbered List"), .edit(.numberedList)),
			.init(String(localized: "Task List"), .edit(.taskList))
		]),
		.init(title: String(localized: "Blocks"), choices: [
			.init(String(localized: "Block Quote"), .edit(.blockQuote)),
			.init(String(localized: "Horizontal Rule"), .edit(.horizontalRule)),
			.init(String(localized: "Table..."), .sheet(.table))
		]),
		.init(title: "", choices: [
			.init(String(localized: "Footnote..."), .sheet(.footnote))
		])
	]
}

struct InsertionCommands: Commands {
	let editors: EditorWindowManager

	var body: some Commands {
		CommandMenu("Insert") {
			Button("Insert...") { editors.insertion?.showMenu() }
				.keyboardShortcut("i", modifiers: [.command, .shift])
				.disabled(editors.insertion == nil)
			Divider()
			ForEach(InsertionSection.sections) { section in
				if section.title.isEmpty {
					actions(section)
				} else {
					Menu(section.title) { actions(section) }
						.disabled(editors.insertion == nil)
				}
			}
		}
	}

	private func actions(_ section: InsertionSection) -> some View {
		ForEach(section.choices) { choice in
			Button(choice.title) { editors.insertion?.perform(choice) }
				.keyboardShortcut(choice.shortcut)
				.disabled(editors.insertion == nil)
		}
	}
}
