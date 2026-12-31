import Carbon.HIToolbox
import SwiftUI

private final class EditorWindow: NSWindow {
	override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
		let accepted = super.makeFirstResponder(responder)
		if accepted, isKeyWindow {
			(windowController as? EditorWindowController)?.responderChanged()
		}
		return accepted
	}

	override func performKeyEquivalent(with event: NSEvent) -> Bool {
		let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
		// Handle the shortcut before the menu can announce its command name.
		if event.type == .keyDown, modifiers == [.command, .option],
			event.charactersIgnoringModifiers == "/",
			let controller = windowController as? EditorWindowController,
			controller.readStatusBar() {
			return true
		}

		if event.type == .keyDown, isKeyWindow, NSApp.modalWindow == nil,
			let controller = windowController as? EditorWindowController,
			controller.insertion.available {
			let keys = modifiers.subtracting([.numericPad, .function])
			if keys == [.command, .option], event.keyCode == kVK_UpArrow || event.keyCode == kVK_DownArrow {
				controller.insertion.moveHeading(event.keyCode == kVK_UpArrow ? .previous : .next)
				return true
			}
			if let character = event.charactersIgnoringModifiers?.lowercased(), character.count == 1,
				let choice = InsertionChoice.directEdit(character: Character(character), modifiers: modifiers) {
				controller.insertion.perform(choice)
				return true
			}
		}

		// Give document tabs precedence over AppKit's next-key-view behavior
		// only for the two tab shortcuts in a multi-document editor window.
		guard event.type == .keyDown, event.keyCode == kVK_Tab,
				modifiers == .control || modifiers == [.control, .shift],
				isKeyWindow, attachedSheet == nil, NSApp.modalWindow == nil,
				let group = tabGroup, group.windows.count > 1,
				let controller = windowController as? EditorWindowController,
				controller.session.sheet == nil,
				(firstResponder as? NSTextView)?.isFieldEditor != true,
				(firstResponder as? NSTextInputClient)?.hasMarkedText() != true else {
			return super.performKeyEquivalent(with: event)
		}

		if modifiers.contains(.shift) {
			selectPreviousTab(nil)
		} else {
			selectNextTab(nil)
		}
		// AppKit can restore a toolbar button as the tab's last responder.
		let destination = group.selectedWindow?.windowController as? EditorWindowController
		destination?.focusEditor()
		return true
	}
}

final class EditorWindowController: NSWindowController, NSWindowDelegate {
	let session: EditorSession
	private weak var manager: EditorWindowManager?
	let insertion: EditorInsertionController
	private let tools: EditorToolbar
	private let scroll = NSTextView.scrollableTextView()
	private let layout: EditorSplitViewController
	var wantsSplit = false
	var sharedDivider: CGFloat?
	var splitDocument: RenderDocument? { layout.document }
	var renderFocused: Bool {
		guard let view = window?.firstResponder as? NSView, let host = splitDocument?.host.view else { return false }
		return view.isDescendant(of: host)
	}

	@discardableResult
	func readStatusBar() -> Bool {
		guard let window, window.isKeyWindow, window.attachedSheet == nil,
				NSApp.modalWindow == nil, let manager, manager.active === session,
				session.sheet == nil, !session.closed, !manager.renderActive else { return false }
		let settings = manager.settings
		session.status.configure(visible: settings.statusBarEnabled, options: settings.statusOptions)
		session.status.read { [weak session, weak window, weak manager] message in
			DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) {
				guard let session, let window, window.isKeyWindow,
						manager?.active === session, session.sheet == nil,
						!session.closed, manager?.renderActive == false else { return }
				EditorAnnouncements.status(message, in: window)
			}
		}
		return true
	}

	func responderChanged() {
		manager?.paneChanged(self)
		tools.updateInsert(in: window?.toolbar)
		window?.toolbar?.validateVisibleItems()
	}

	init(session: EditorSession, manager: EditorWindowManager) {
		self.session = session
		self.manager = manager
		insertion = EditorInsertionController(text: scroll.documentView as? NSTextView, session: session,
												settings: manager.settings)
		tools = EditorToolbar(session: session, manager: manager, insertion: insertion)
		let editor = EditorView(session: session, store: manager.store, scroll: scroll)
			.ghostTheme(manager.settings)
		let host = NSHostingController(rootView: editor)
		host.sizingOptions = []
		layout = EditorSplitViewController(editor: host)
		let window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: GhostSize.editorWidth,
													height: GhostSize.defaultHeight),
								styleMask: [.titled, .closable, .miniaturizable, .resizable],
								backing: .buffered, defer: false)
		super.init(window: window)
		window.isReleasedWhenClosed = false
		window.isRestorable = false
		window.tabbingIdentifier = "ghostWriter.editors"
		window.contentMinSize = NSSize(width: GhostSize.editor, height: GhostSize.windowHeight)
		window.contentViewController = layout
		window.toolbarStyle = .expanded
		window.toolbar = tools.makeToolbar()
		window.setContentSize(NSSize(width: GhostSize.editorWidth, height: GhostSize.defaultHeight))
		host.view.layoutSubtreeIfNeeded()
		window.initialFirstResponder = scroll.documentView
		window.delegate = self
		session.editedStateChanged = { [weak window] edited in
			if window?.isDocumentEdited != edited { window?.isDocumentEdited = edited }
		}
		session.render.presentWindow = { [weak self] in
			guard let self else { return }
			self.manager?.showPreview(for: self)
		}
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	func updateTitle(_ title: String) {
		guard let window else { return }
		if window.representedURL != session.url { window.representedURL = session.url }
		if window.title != title { window.title = title }
	}

	func showEditor() {
		guard let window, !session.closed else { return }
		if window.isMiniaturized { window.deminiaturize(nil) }
		window.tabGroup?.selectedWindow = window
		window.makeKeyAndOrderFront(nil)
		focusEditor()
	}

	func focusEditor() {
		if let window, window.isKeyWindow, window.attachedSheet == nil,
			!session.closed, !session.cloudDisconnected, session.sheet == nil,
			let text = scroll.documentView, text.acceptsFirstResponder, window.firstResponder !== text {
			window.makeFirstResponder(text)
		}
	}

	func showSplit(transferring document: RenderDocument? = nil) {
		guard let window, let manager, !session.closed, splitDocument == nil else { return }
		wantsSplit = true
		let content = document ?? RenderDocument(session: session, manager: manager)
		layout.show(content, in: window)
		session.render.openSplit(session, settings: manager.settings,
								fontSize: NSFont.preferredFont(forTextStyle: .body).pointSize)
		focusEditor()
	}

	func hideSplit() {
		wantsSplit = false
		sharedDivider = nil
		guard let window, splitDocument != nil else { return }
		layout.hide(in: window)
		session.render.closePreview()
		focusEditor()
	}

	func focusRender() {
		guard let surface = splitDocument?.surface, window?.isKeyWindow == true else { return }
		if surface.web?.window === window {
			surface.focus()
		} else {
			surface.focusOnLoad = true
		}
	}

	override func newWindowForTab(_ sender: Any?) {
		guard session.sheet == nil else { return }
		manager?.newDocument(tabIn: self)
	}

	func windowDidBecomeKey(_ notification: Notification) {
		window?.labelNativeToolbar(String(localized: "Editor"))
		tools.updateInsert(in: window?.toolbar)
		manager?.activated(self)
		if let sharedDivider {
			layout.applyDividerFraction(sharedDivider)
			self.sharedDivider = nil
		}
		if let file = session.libraryURL, manager?.store.cloudStorage?.contains(file) == true { session.checkForExternalChanges() }
	}
	func windowDidResignKey(_ notification: Notification) {
		insertion.resigned()
		if let fraction = layout.dividerFraction, let group = window?.tabGroup {
			for sibling in group.windows where sibling !== window {
				(sibling.windowController as? EditorWindowController)?.sharedDivider = fraction
			}
		}
		splitDocument?.surface.focusOnLoad = false
		manager?.resigned(session)
	}

	private var reviewingClose = false

	func reviewAndClose() async -> Bool {
		guard !reviewingClose, !session.closed, let window, let manager else { return false }
		reviewingClose = true
		defer { reviewingClose = false }
		guard await ExternalDocumentController.confirmClose(session, window: window, manager: manager) else { return false }
		guard !session.closed else { return true }
		window.close()
		return true
	}

	func windowShouldClose(_ sender: NSWindow) -> Bool {
		guard session.libraryURL == nil, session.buffer.dirty else { return session.prepareToClose() }
		Task { _ = await reviewAndClose() }
		return false
	}

	func windowWillClose(_ notification: Notification) {
		insertion.closeWindows()
		session.render.presentWindow = nil
		manager?.closed(self)
	}
}
