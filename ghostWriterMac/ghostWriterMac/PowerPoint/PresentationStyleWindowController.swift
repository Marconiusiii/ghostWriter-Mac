import AppKit
import Observation

@MainActor @Observable final class PresentationStyleSession {
	enum Category: String, CaseIterable, Identifiable {
		case typography = "Typography", colors = "Colors", layout = "Layout"
		var id: Self { self }
	}

	let store: PresentationStyleStore
	private(set) var original: PresentationStyleFile
	private let root: URL?
	private(set) var isNew: Bool
	var draft: PresentationStyle
	var title: String { String(localized: "\(original.name) — PowerPoint Styler") }
	var pendingColor: String?
	var preview: PresentationStyle {
		var result = draft
		if let pendingColor { result[color: color] = pendingColor }
		return result
	}

	func finishColor(accept: Bool) {
		if accept, let pendingColor {
			draft[color: color] = pendingColor
			invalidColor = false
		}
		pendingColor = nil
	}

	func restoreDefaults() {
		let theme = draft.theme
		draft = PresentationStyle()
		draft.theme = theme
		invalidColor = false
	}
	var category: Category? = .typography
	var role = PresentationText.body
	var color = PresentationColor.background
	var invalidColor = false
	var saving = false
	var changed: Bool { isNew || draft != original.style || invalidColor }
	var canSave: Bool { changed && pendingColor == nil && !invalidColor && !saving }
	var status: PresentationStyleEvaluator.Status {
		let evaluator = PresentationStyleEvaluator(style: preview)
		switch category ?? .typography {
		case .typography: return evaluator.typography(role)
		case .colors: return evaluator.contrast(color)
		case .layout: return evaluator.layout()
		}
	}

	init(_ entry: PresentationStyleFile, store: PresentationStyleStore, isNew: Bool = false) {
		self.isNew = isNew
		root = store.root
		original = entry
		draft = entry.style
		self.store = store
	}

	func save() async throws {
		guard canSave, root == store.root else { throw PresentationStyleStorage.Failure.unavailable }
		saving = true
		defer { saving = false }
		original = try await store.save(draft, name: original.name, replacing: isNew ? nil : original,
			newID: isNew ? original.id : nil)
		isNew = false
	}
}

private final class PresentationStyleWindow: NSWindow {
	override func performKeyEquivalent(with event: NSEvent) -> Bool {
		let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
		guard event.type == .keyDown, modifiers == [.command, .option],
			event.charactersIgnoringModifiers == "/", isKeyWindow, attachedSheet == nil,
			NSApp.modalWindow == nil, let controller = windowController as? PresentationStyleWindowController else {
			return super.performKeyEquivalent(with: event)
		}
		controller.read()
		return true
	}
}

@MainActor final class PresentationStyleWindowController: NSWindowController, NSWindowDelegate {
	@MainActor @Observable final class Windows {
		var active: PresentationStyleWindowController?
		var editors: [String: PresentationStyleWindowController] = [:]
	}
	static let windows = Windows()
	let session: PresentationStyleSession
	private var reviewing = false
	var onCreated: (() -> Void)?

	init(session: PresentationStyleSession, content: NSViewController, size: NSSize) {
		self.session = session
		let window = PresentationStyleWindow(contentViewController: content)
		super.init(window: window)
		window.title = session.title
		window.isDocumentEdited = session.changed
		window.tabbingMode = .disallowed
		window.isReleasedWhenClosed = false
		window.setContentSize(size)
		window.center()
		window.delegate = self
		Self.windows.editors[session.original.id] = self
	}

	required init?(coder: NSCoder) { nil }

	func windowDidBecomeKey(_ notification: Notification) { Self.windows.active = self }
	func windowDidResignKey(_ notification: Notification) {
		if Self.windows.active === self { Self.windows.active = nil }
	}

	func windowWillClose(_ notification: Notification) {
		Self.windows.editors[session.original.id] = nil
		windowDidResignKey(notification)
	}

	func windowShouldClose(_ sender: NSWindow) -> Bool {
		guard !reviewing, !session.saving, sender.attachedSheet == nil else { return false }
		guard session.changed else { return true }
		Task { await reviewAndClose() }
		return false
	}

	func read() {
		if let window { EditorAnnouncements.status(session.status.message, in: window) }
	}

	func cancel() {
		guard !reviewing, !session.saving, session.pendingColor == nil else { return }
		window?.close()
	}

	func save(closeAfterSaving: Bool = false) {
		guard !reviewing, !session.saving, session.pendingColor == nil, !session.invalidColor else { return }
		guard session.changed else {
			if closeAfterSaving { window?.close() }
			return
		}
		reviewing = true
		Task {
			defer { reviewing = false }
			guard await saveChanges() else { return }
			if closeAfterSaving { window?.close() }
		}
	}

	private func saveChanges() async -> Bool {
		do {
			try await session.save()
			onCreated?()
			onCreated = nil
			window?.isDocumentEdited = false
			return true
		} catch {
			if let window {
				let alert = NSAlert()
				alert.messageText = String(localized: "Could not save \(session.original.name).")
				alert.informativeText = error.localizedDescription
				await alert.beginSheetModal(for: window)
			}
			return false
		}
	}

	func reviewAndClose() async -> Bool {
		guard let window, !reviewing, !session.saving, window.attachedSheet == nil else { return false }
		if session.pendingColor != nil {
			NSColorPanel.shared.close()
		}
		reviewing = true
		defer { reviewing = false }
		if session.changed {
			window.makeKeyAndOrderFront(nil)
			let alert = NSAlert()
			alert.messageText = String(localized: "Save changes to “\(session.original.name)”?")
			if session.invalidColor {
				alert.informativeText = String(localized: "Cancel and enter a valid hex color before saving.")
			} else {
				alert.addButton(withTitle: String(localized: "Save"))
			}
			alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
			alert.addButton(withTitle: String(localized: "Don’t Save"))
			let response = await alert.beginSheetModal(for: window)
			if response == .alertFirstButtonReturn && !session.invalidColor {
				guard await saveChanges() else { return false }
			} else if response != (session.invalidColor ? .alertSecondButtonReturn : .alertThirdButtonReturn) {
				return false
			}
		}
		window.close()
		return true
	}

	static func closeEditors() async -> Bool {
		for editor in Array(windows.editors.values) {
			guard await editor.reviewAndClose() else { return false }
		}
		return true
	}
}
