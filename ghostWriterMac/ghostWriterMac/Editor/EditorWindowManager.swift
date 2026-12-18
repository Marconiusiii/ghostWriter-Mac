import AppKit
import Observation

@MainActor @Observable final class EditorWindowManager {
	let store: DocumentStore
	let settings: AppSettings
	private(set) var active: EditorSession?
	private var focusedInsertion: EditorInsertionController?
	var insertion: EditorInsertionController? {
		guard let active, active.sheet == nil, !active.cloudDisconnected else { return nil }
		return focusedInsertion
	}
	private(set) var renderActive = false
	private(set) var splitActive = false
	private(set) var renderFocused = false
	@ObservationIgnored private var controllers: [EditorWindowController] = []
	@ObservationIgnored private var previews: [RenderWindowController] = []
	@ObservationIgnored private var nextOrigin: NSPoint?

	init(store: DocumentStore, settings: AppSettings) {
		self.store = store
		self.settings = settings
		store.presentEditor = { [weak self] session, mode in self?.show(session, mode: mode) }
		store.dismissEditor = { [weak self] session in self?.controller(for: session)?.close() }
		store.updateTitle = { [weak self] session in self?.controller(for: session)?.updateTitle() }
	}

	func openPanel() {
		openFiles(ExternalDocumentController.chooseFiles())
	}

	func openFiles(_ urls: [URL]) {
		var failures: [String] = []
		for url in urls {
			do {
				let document = try ExternalMarkdownDocument(url)
				if store.containsLibraryFile(document.url) {
					guard !store.working, !store.disconnected, store.documents.contains(where: { $0.path == document.url.path }) else {
						failures.append("Open \(url.lastPathComponent) from the Library.")
						continue
					}
					let priorFailure = store.failure
					if store.open(document.url) == nil {
						failures.append(store.failure ?? "Open \(url.lastPathComponent) from the Library.")
						store.failure = priorFailure
					}
				} else {
					let session = try store.editorSessions.openExternal(document)
					show(session, mode: nil)
				}
			} catch {
				let reason: String
				switch error {
				case CocoaError.fileReadInapplicableStringEncoding:
					reason = "Save the file as UTF-8 and open it again."
				case CocoaError.fileReadUnsupportedScheme, CocoaError.fileReadInvalidFileName:
					reason = "Choose a .md or .markdown file."
				case is DocumentAvailability:
					reason = error.localizedDescription
				default:
					reason = "Check the file's location and permissions."
				}
				failures.append("\(url.lastPathComponent). \(reason)")
			}
		}
		ExternalDocumentController.report(failures)
	}

	func prepareToQuit() -> Bool {
		guard store.saveLibraryEditors() else { return false }
		let external = store.editorSessions.all.filter { $0.libraryURL == nil }
		for session in external {
			guard let window = controller(for: session)?.window,
					ExternalDocumentController.confirmClose(session, window: window) else { return false }
		}
		// Commit discard decisions only after every document has been reviewed.
		for session in external { store.finish(session) }
		return true
	}

	private func controller(for session: EditorSession) -> EditorWindowController? {
		controllers.first { $0.session === session }
	}

	private func show(_ session: EditorSession, mode: DocumentOpeningPreference?) {
		if let window = controller(for: session)?.window {
			if window.isMiniaturized { window.deminiaturize(nil) }
			window.tabGroup?.selectedWindow = window
			window.makeKeyAndOrderFront(nil)
			return
		}
		let controller = EditorWindowController(session: session, manager: self)
		guard let window = controller.window else { return }
		let destination = controllers.first?.window
		controllers.append(controller)
		if (mode ?? settings.documentOpening) == .tabs, let destination {
			if destination.isMiniaturized { destination.deminiaturize(nil) }
			destination.addTabbedWindow(window, ordered: .above)
			window.tabGroup?.selectedWindow = window
		} else {
			// An explicit new window overrides the system's automatic grouping.
			window.tabbingMode = .disallowed
			window.center()
			if let nextOrigin {
				self.nextOrigin = window.cascadeTopLeft(from: nextOrigin)
			} else {
				nextOrigin = window.cascadeTopLeft(from: NSPoint(x: window.frame.minX, y: window.frame.maxY))
			}
		}
		window.makeKeyAndOrderFront(nil)
		window.tabbingMode = .automatic
	}

	func showPreview(for editor: EditorWindowController) {
		guard let window = editor.window, !editor.session.closed else { return }
		if settings.liveRendering, let selected = window.tabGroup?.selectedWindow, selected !== window {
			editor.session.render.suspendPreview()
			return
		}
		let existing = previews.first { $0.belongs(to: window) }
		if editor.wantsSplit || settings.renderLocation == .split {
			if editor.splitDocument == nil { enableSplit(editor) }
			if !window.isKeyWindow { editor.showEditor() }
			editor.focusRender()
			return
		}
		let preview: RenderWindowController
		if let existing {
			preview = existing
			preview.display(editor, explicit: true)
		} else {
			preview = RenderWindowController(editor: editor, manager: self)
			previews.append(preview)
			let frame = window.frame
			preview.window?.cascadeTopLeft(from: NSPoint(x: frame.minX + GhostSpace.margin,
														y: frame.maxY - GhostSpace.margin))
		}
		guard let target = preview.window else { return }
		if target.isMiniaturized { target.deminiaturize(nil) }
		target.makeKeyAndOrderFront(nil)
	}

	private func tabs(of editor: EditorWindowController) -> [EditorWindowController] {
		guard let group = editor.window?.tabGroup else { return [editor] }
		return group.windows.compactMap { $0.windowController as? EditorWindowController }
	}

	func toggleSplit() {
		guard let active, active.sheet == nil, let editor = controller(for: active) else { return }
		if editor.wantsSplit {
			for tab in tabs(of: editor) { tab.hideSplit() }
			splitActive = false
			renderFocused = false
		} else {
			enableSplit(editor)
			editor.showEditor()
		}
	}

	private func enableSplit(_ editor: EditorWindowController) {
		guard let window = editor.window else { return }
		let preview = previews.first { $0.belongs(to: window) }
		let documents = preview?.takeDocuments() ?? [:]
		// Create other panes on first selection, unless they already have a web view.
		for tab in tabs(of: editor) {
			tab.wantsSplit = true
			if tab === editor || documents[tab.session.id] != nil {
				tab.showSplit(transferring: documents[tab.session.id])
			}
		}
		splitActive = true
	}

	func paneChanged(_ editor: EditorWindowController) {
		guard active === editor.session, !renderActive else { return }
		focusedInsertion = editor.insertion.editorFocused ? editor.insertion : nil
		renderFocused = editor.renderFocused
	}

	var renderSearch: RenderSurface? {
		guard renderFocused, let active, active.sheet == nil else { return nil }
		if renderActive {
			return previews.first { $0.session === active }?.currentSurface
		}
		return controller(for: active)?.splitDocument?.surface
	}

	func focusRender() {
		guard let active, active.sheet == nil else { return }
		controller(for: active)?.focusRender()
	}

	func updatePreviewTitle(for session: EditorSession) {
		previews.first { $0.session === session }?.updateTitle()
	}

	func transferPreview(of session: EditorSession, to destination: RenderWindowController) {
		for preview in previews where preview !== destination {
			preview.releaseDocument(session)
		}
	}

	func closedPreview(_ preview: RenderWindowController) {
		previews.removeAll { $0 === preview }
	}

	func showEditor() {
		guard renderFocused, let active, active.sheet == nil else { return }
		controller(for: active)?.showEditor()
	}

	func activated(_ controller: EditorWindowController) {
		controllers.removeAll { $0 === controller }
		controllers.insert(controller, at: 0)
		renderActive = false
		active = controller.session
		if tabs(of: controller).contains(where: { $0.wantsSplit }) {
			controller.showSplit()
		}
		splitActive = controller.wantsSplit
		paneChanged(controller)
		if let window = controller.window {
			previews.first { $0.belongs(to: window) }?.followSelection()
		}
	}

	func activatedRender(_ session: EditorSession) {
		focusedInsertion = nil
		renderActive = true
		renderFocused = true
		splitActive = false
		active = session
	}

	func resigned(_ session: EditorSession, render: Bool = false) {
		guard active === session, renderActive == render else { return }
		focusedInsertion = nil
		active = nil
		renderActive = false
		renderFocused = false
		splitActive = false
	}

	func closed(_ controller: EditorWindowController) {
		resigned(controller.session)
		for preview in previews { preview.editorClosed(controller) }
		controllers.removeAll { $0 === controller }
		if !controller.session.closed { store.finish(controller.session) }
	}
}
