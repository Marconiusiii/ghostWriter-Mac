import AppKit

final class EditorInsertionController: NSObject, NSMenuItemValidation, NSToolbarItemValidation {
	private weak var text: NSTextView?
	private let session: EditorSession
	private let settings: AppSettings

	private var windows: [InsertionWindowController.Kind: InsertionWindowController] = [:]
	private var applying = false
	private var didApply = false
	private var pendingInput: (end: Int, value: String)?
	private lazy var announcements = EditorAnnouncements(settings: settings) { [weak self] in
		self?.available == true
	}

	func resigned() {
		pendingInput = nil
		announcements.reset()
	}

	func willChange(range: NSRange, replacement: String?) {
		pendingInput = nil
		guard !applying, settings.editorVerbosity == .full, available,
				let replacement, replacement.utf16.count <= 2, replacement.count == 1, let text,
				text.undoManager?.isUndoing != true, text.undoManager?.isRedoing != true,
				range == text.selectedRange() else { return }
		pendingInput = (range.location + replacement.utf16.count, replacement)
	}

	func changed() {
		defer { pendingInput = nil }
		if applying {
			didApply = true
			return
		}
		guard let input = pendingInput, let text, !text.hasMarkedText(),
				let source = text.textStorage?.mutableString, input.end <= source.length,
				source.substring(with: NSRange(location: input.end - input.value.utf16.count,
											length: input.value.utf16.count)) == input.value else {
			announcements.clearCompletion()
			return
		}
		announcements.typed(in: source, caret: input.end, committed: input.value)
	}

	private func replace(in text: NSTextView, range: NSRange, with value: String) -> Bool {
		applying = true
		didApply = false
		defer { applying = false }
		text.insertText(value, replacementRange: range)
		return didApply
	}

	init(text: NSTextView?, session: EditorSession, settings: AppSettings) {
		self.text = text
		self.session = session
		self.settings = settings
	}

	var editorFocused: Bool {
		guard let text else { return false }
		return text.window?.firstResponder === text
	}

	var available: Bool {
		guard let text, let window = text.window else { return false }
		return window.isKeyWindow && editorFocused && window.attachedSheet == nil &&
			session.sheet == nil && !session.closed && !session.cloudDisconnected &&
			text.isEditable && !text.hasMarkedText() && text.selectedRanges.count == 1
	}

	func perform(_ choice: InsertionChoice) {
		guard available, let text else { return }
		let selection = text.selectedRange()
		switch choice.action {
		case .edit(let command):
			apply(command, selection: selection)
		case .window(let kind):
			if let existing = windows[kind] {
				existing.showWindow(nil)
				return
			}
			let label = kind == .link ? (text.string as NSString).substring(with: selection) : ""
			let controller = InsertionWindowController(kind: kind, label: label, settings: settings,
				session: session, insert: { [weak self] command in
					self?.insertFromWindow(command) == true
				}, didClose: { [weak self] in
					self?.windows[kind] = nil
				})
			windows[kind] = controller
			controller.showWindow(nil)
		}
	}

	func closeWindows() {
		for controller in Array(windows.values) { controller.close() }
	}

	private func insertFromWindow(_ command: MarkdownInsertionCommand) -> Bool {
		guard let text, let editor = text.window?.windowController as? EditorWindowController,
			!session.closed, !session.cloudDisconnected, session.sheet == nil,
			text.window?.attachedSheet == nil, text.isEditable, !text.hasMarkedText(),
			text.selectedRanges.count == 1 else { return false }
		// Use this editor's native selection, even if another tab became active.
		// A range captured when opening the window can go stale after an edit.
		editor.showEditor()
		guard available else { return false }
		return apply(command, selection: text.selectedRange(), fromWindow: true)
	}

	@discardableResult
	private func apply(_ command: MarkdownInsertionCommand, selection: NSRange, fromWindow: Bool = false) -> Bool {
		guard let text, text.isEditable, !text.hasMarkedText(), !session.closed, !session.cloudDisconnected,
				let source = text.textStorage?.mutableString,
				let edit = MarkdownEdit(command, in: source, selected: selection,
										unit: settings.indentUnit) else { return false }
		text.breakUndoCoalescing()
		if edit.range.length != 0 || !edit.replacement.isEmpty {
			guard replace(in: text, range: edit.range, with: edit.replacement) else { return false }
		}
		text.setSelectedRange(edit.selection)
		text.scrollRangeToVisible(edit.selection)
		announcements.confirm(edit.confirmation, end: NSMaxRange(edit.selection), fromSheet: fromWindow)
		text.breakUndoCoalescing()
		return true
	}

	func continueList() -> Bool {
		guard settings.automaticLists, available, let text else { return false }
		let selection = text.selectedRange()
		guard selection.length == 0, let source = text.textStorage?.mutableString,
				let edit = ListContinuation.editorReturn(in: source, at: selection.location, unit: settings.indentUnit) else { return false }
		if replace(in: text, range: edit.range, with: edit.text) {
			announcements.confirm(edit.announcement, end: NSMaxRange(text.selectedRange()))
		}
		return true
	}

	func validateToolbarItem(_ item: NSToolbarItem) -> Bool { available }

	func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { available }

	@objc private func choose(_ item: NSMenuItem) {
		if let choice = item.representedObject as? InsertionChoice { perform(choice) }
	}

	private func item(_ choice: InsertionChoice) -> NSMenuItem {
		let item = NSMenuItem(title: choice.title, action: #selector(choose(_:)), keyEquivalent: "")
		item.target = self
		item.representedObject = choice
		return item
	}

	func menu() -> NSMenu {
		let menu = NSMenu(title: String(localized: "Insert"))
		for section in InsertionSection.sections {
			if section.title.isEmpty {
				for choice in section.choices { menu.addItem(item(choice)) }
			} else {
				let parent = NSMenuItem(title: section.title, action: nil, keyEquivalent: "")
				let submenu = NSMenu(title: section.title)
				for choice in section.choices { submenu.addItem(item(choice)) }
				parent.submenu = submenu
				menu.addItem(parent)
			}
		}
		return menu
	}

	@objc func showOutline() {
		guard available else { return }
		session.present(.outline, inRender: false)
	}

	@objc func showJumpToLine() {
		guard available else { return }
		session.present(.jumpToLine, inRender: false)
	}

	func moveHeading(_ direction: HeadingNavigationDirection) {
		guard available else { return }
		session.headings.move(direction)
	}

	@objc private func showReference() {
		MarkdownReferenceWindow.show(settings: settings)
	}

	func extend(_ context: NSMenu) {
		let insert = NSMenuItem(title: String(localized: "Insert"), action: nil, keyEquivalent: "")
		insert.submenu = menu()
		context.addItem(.separator())
		let outline = NSMenuItem(title: String(localized: "Document Outline"), action: #selector(showOutline), keyEquivalent: "")
		outline.target = self
		context.addItem(outline)
		let jump = NSMenuItem(title: String(localized: "Jump to Line..."), action: #selector(showJumpToLine), keyEquivalent: "")
		jump.target = self
		context.addItem(jump)
		context.addItem(insert)
		let reference = NSMenuItem(title: String(localized: "Markdown Reference"), action: #selector(showReference), keyEquivalent: "")
		reference.target = self
		context.addItem(reference)
		if let text, text.selectedRange().length > 0 {
			for choice in InsertionSection.emphasis { context.addItem(item(choice)) }
			for choice in InsertionChoice.indentation { context.addItem(item(choice)) }
		}
	}

	func showMenu() {
		guard available, let text, let window = text.window else { return }
		let rect = text.firstRect(forCharacterRange: text.selectedRange(), actualRange: nil)
		let point = window.convertPoint(fromScreen: NSPoint(x: rect.minX, y: rect.minY))
		menu().popUp(positioning: nil, at: text.convert(point, from: nil), in: text)
	}
}
