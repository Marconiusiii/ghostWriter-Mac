import AppKit
import UniformTypeIdentifiers

@MainActor enum ExternalDocumentController {
	static func chooseFiles() -> [URL] {
		let panel = NSOpenPanel()
		panel.allowedContentTypes = [ExternalMarkdownDocument.type]
		panel.allowsMultipleSelection = true
		panel.canChooseDirectories = false
		return panel.runModal() == .OK ? panel.urls : []
	}

	static func chooseImports() -> [URL] {
		let panel = NSOpenPanel()
		panel.title = String(localized: "Import")
		panel.prompt = String(localized: "Choose")
		panel.allowedContentTypes = DocumentImportFormat.contentTypes
		panel.allowsMultipleSelection = true
		panel.canChooseDirectories = false
		return panel.runModal() == .OK ? panel.urls : []
	}

	static func report(_ failures: [String]) {
		guard !failures.isEmpty else { return }
		let alert = NSAlert()
		alert.messageText = failures.count == 1 ? String(localized: "Could not open document") : String(localized: "Could not open documents")
		alert.informativeText = failures.joined(separator: "\n")
		alert.runModal()
	}

	// Use a modal decision so Close All and Quit review one document at a time.
	static func confirmClose(_ session: EditorSession, window: NSWindow, manager: EditorWindowManager) async -> Bool {
		guard window.attachedSheet == nil, session.sheet == nil else { return false }
		guard session.libraryURL == nil, session.buffer.dirty else { return session.prepareToClose() }
		if window.isMiniaturized { window.deminiaturize(nil) }
		window.tabGroup?.selectedWindow = window
		window.makeKeyAndOrderFront(nil)
		let alert = NSAlert()
		alert.messageText = String(localized: "Save changes to \"\(session.url?.lastPathComponent ?? session.title)\"?")
		alert.informativeText = String(localized: "If you don't save, your changes will be lost.")
		alert.addButton(withTitle: String(localized: "Save"))
		alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
		let discard = alert.addButton(withTitle: String(localized: "Don't Save"))
		discard.hasDestructiveAction = true
		discard.keyEquivalent = "d"
		discard.keyEquivalentModifierMask = .command
		switch alert.runModal() {
		case .alertFirstButtonReturn:
			return await withCheckedContinuation { continuation in
				manager.save(session) { continuation.resume(returning: $0) }
			}
		case .alertThirdButtonReturn: return true
		default: return false
		}
	}
}
