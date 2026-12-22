import AppKit
import Observation

@MainActor @Observable final class PresentationStyleSession {
	enum Category: String, CaseIterable, Identifiable {
		case typography = "Typography", colors = "Colors", layout = "Layout"
		var id: Self { self }
	}

	let store: PresentationStyleStore
	private(set) var original: PresentationStyleFile
	var draft: PresentationStyle
	var category: Category? = .typography
	var role = PresentationText.body
	var color = PresentationColor.background
	var invalidColor = false
	var saving = false
	var changed: Bool { draft != original.style || invalidColor }
	var canSave: Bool { changed && !invalidColor && !saving }
	var status: PresentationStyleEvaluator.Status {
		let evaluator = PresentationStyleEvaluator(style: draft)
		switch category ?? .typography {
		case .typography: return evaluator.typography(role)
		case .colors: return evaluator.contrast(color)
		case .layout: return evaluator.layout()
		}
	}

	init(_ entry: PresentationStyleFile, store: PresentationStyleStore) {
		original = entry
		draft = entry.style
		self.store = store
	}

	func save() async throws {
		guard canSave else { throw PresentationStyleStorage.Failure.unavailable }
		saving = true
		defer { saving = false }
		original = try await store.save(draft, name: original.name, replacing: original)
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

	init(session: PresentationStyleSession, content: NSViewController, size: NSSize) {
		self.session = session
		let window = NSWindow(contentViewController: content)
		super.init(window: window)
		window.title = "\(session.original.name) — PowerPoint Styler"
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

	func save() {
		Task { _ = await saveChanges() }
	}

	private func saveChanges() async -> Bool {
		do {
			try await session.save()
			window?.isDocumentEdited = false
			return true
		} catch {
			if let window {
				let alert = NSAlert()
				alert.messageText = "Could not save \(session.original.name)."
				alert.informativeText = error.localizedDescription
				await alert.beginSheetModal(for: window)
			}
			return false
		}
	}

	func reviewAndClose() async -> Bool {
		guard let window, !reviewing, !session.saving, window.attachedSheet == nil else { return false }
		reviewing = true
		defer { reviewing = false }
		if session.changed {
			window.makeKeyAndOrderFront(nil)
			let alert = NSAlert()
			alert.messageText = "Save changes to “\(session.original.name)”?"
			if session.invalidColor {
				alert.informativeText = "Cancel and enter a valid hex color before saving."
			} else {
				alert.addButton(withTitle: "Save")
			}
			alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
			alert.addButton(withTitle: "Don’t Save")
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
