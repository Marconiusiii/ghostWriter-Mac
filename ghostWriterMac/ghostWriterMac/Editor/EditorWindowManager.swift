import AppKit
import Observation

@MainActor @Observable final class EditorWindowManager {
	let store: DocumentStore
	let settings: AppSettings
	private(set) var active: EditorSession?
	private(set) var importController: DocumentImportController?

	func importDocuments(showLibrary: @escaping () -> Void) {
		guard importController == nil, active?.sheet == nil else { return }
		let controller = DocumentImportController(editors: self, showLibrary: showLibrary)
		importController = controller
		controller.start { [weak self] in self?.importController = nil }
	}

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
		store.updateTitle = { [weak self] _ in self?.refreshWindowTitles() }
	}

	func openWelcomeDocument() {
		do {
			let session = try store.editorSessions.untitled(text: WelcomeDocument.markdown())
			show(session, mode: nil)
		} catch {
			ExternalDocumentController.report([String(localized: "Could not load the Welcome document. Reinstall ghostWriter Markdown to restore it.")])
		}
	}

	func newDocument(tabIn parent: EditorWindowController? = nil) {
		do {
			let session = try store.editorSessions.untitled()
			show(session, mode: parent == nil ? nil : .tabs, parent: parent)
		} catch {
			ExternalDocumentController.report([String(localized: "Could not create a document. Close unused windows and try again.")])
		}
	}

	func saveToLibrary(_ session: EditorSession, completion: ((Bool) -> Void)? = nil) {
		guard !session.closed, session.sheet == nil, session.libraryURL == nil else {
			completion?(false)
			return
		}
		guard !store.working, !store.disconnected else {
			session.failure = String(localized: "The Library is unavailable. Check the Library in Settings or choose Ask Where to Save in General.")
			completion?(false)
			return
		}
		session.librarySaveCompletion = completion
		session.present(.saveToLibrary, inRender: renderActive && active === session)
	}

	func save(_ session: EditorSession, completion: ((Bool) -> Void)? = nil) {
		guard !session.closed, session.sheet == nil else {
			completion?(false)
			return
		}
		if session.url != nil {
			let result: Bool
			if let file = session.externalDocument, file.fromProject, session.buffer.dirty,
				let access = settings.projectFolders.writeAccess(for: file.url) {
				result = session.save(using: access)
			} else {
				result = ProjectLinkController.authorizeSave(session) && session.save()
			}
			completion?(result)
			return
		}
		if settings.newDocumentDestination == .library {
			saveToLibrary(session, completion: completion)
			return
		}
		let panel = NSSavePanel()
		panel.allowedContentTypes = [ExternalMarkdownDocument.type]
		panel.nameFieldStringValue = session.title + ".md"
		guard panel.runModal() == .OK, let target = panel.url else {
			completion?(false)
			return
		}
		do {
			let document = try ExternalMarkdownDocument(target, creating: true)
			guard !store.containsLibraryFile(document.url) else {
				session.failure = String(localized: "Use Save to Library to save in this folder.")
				completion?(false)
				return
			}
			let replacing = FileManager.default.fileExists(atPath: document.url.path)
			try store.editorSessions.saveDraft(session, to: document, replacing: replacing)
			refreshWindowTitles()
			completion?(true)
		} catch {
			session.failure = error is LibraryError || error is DocumentAvailability ? error.localizedDescription :
				String(localized: "Could not save \(target.lastPathComponent). Check permissions or choose another location.")
			completion?(false)
		}
	}

	func openPanel() {
		openFiles(ExternalDocumentController.chooseFiles())
	}

	func openFiles(_ urls: [URL], fromProject: Bool = false) {
		var failures: [String] = []
		for url in urls {
			do {
				let document = try ExternalMarkdownDocument(url, fromProject: fromProject)
				if store.containsLibraryFile(document.url) {
					guard !store.working, !store.disconnected, store.documents.contains(where: { $0.path == document.url.path }) else {
						failures.append(String(localized: "Open \(url.lastPathComponent) from the Library."))
						continue
					}
					let priorFailure = store.failure
					if store.open(document.url) == nil {
						failures.append(store.failure ?? String(localized: "Open \(url.lastPathComponent) from the Library."))
						store.failure = priorFailure
					}
				} else {
					let session = try store.editorSessions.openExternal(document)
					if !fromProject, session.externalDocument?.fromProject == true { session.externalDocument = document }
					show(session, mode: nil)
				}
			} catch {
				let reason: String
				switch error {
				case CocoaError.fileReadInapplicableStringEncoding:
					reason = String(localized: "Save the file as UTF-8 and open it again.")
				case CocoaError.fileReadUnsupportedScheme, CocoaError.fileReadInvalidFileName:
					reason = String(localized: "Choose a .md or .markdown file.")
				case is DocumentAvailability:
					reason = error.localizedDescription
				default:
					reason = String(localized: "Check the file's location and permissions.")
				}
				failures.append(String(localized: "\(url.lastPathComponent). \(reason)"))
			}
		}
		ExternalDocumentController.report(failures)
	}

	func prepareToQuit() async -> Bool {
		guard store.saveLibraryEditors() else { return false }
		let external = store.editorSessions.all.filter { $0.libraryURL == nil }
		var discarded: [UUID: Data] = [:]
		for session in external {
			guard let window = controller(for: session)?.window,
					await ExternalDocumentController.confirmClose(session, window: window, manager: self) else { return false }
			if session.buffer.dirty { discarded[session.id] = session.buffer.exportData }
		}
		// A Library sheet can leave other windows editable while Quit is pending.
		// Never discard something written after its window was reviewed.
		guard store.saveLibraryEditors() else { return false }
		for session in store.editorSessions.all where session.libraryURL == nil && session.buffer.dirty {
			guard discarded[session.id] == session.buffer.exportData else { return false }
		}
		for session in external where !session.closed { store.finish(session) }
		return true
	}

	private func controller(for session: EditorSession) -> EditorWindowController? {
		controllers.first { $0.session === session }
	}

	private func show(_ session: EditorSession, mode: DocumentOpeningPreference?, parent: EditorWindowController? = nil) {
		if let window = controller(for: session)?.window {
			if window.isMiniaturized { window.deminiaturize(nil) }
			window.tabGroup?.selectedWindow = window
			window.makeKeyAndOrderFront(nil)
			return
		}
		session.render.requestAccess = { [weak self, weak session] source in
			guard let self, let session, active === session, let file = session.externalURL,
					let window = NSApp.keyWindow else { return .cancel }
			return await ProjectLinkController.request(source, document: file, store: settings.projectFolders,
														window: window, image: true)
		}
		session.render.recoverImages = { [weak self, weak session] missing, text in
			guard let self, let session, self.active === session, let window = NSApp.keyWindow,
				window.attachedSheet == nil, let file = session.url else { return nil }
			guard let found = await MissingResourcesView.locate(missing, window: window, settings: self.settings,
				document: file, external: session.externalURL != nil), !session.closed, session.url == file else { return nil }
			if !found.isEmpty, let library = session.libraryURL {
				guard let updated = try await MissingResourcesView.repair(found, text: text, library: library,
					store: self.store, window: window) else { return nil }
				if updated != text { return [:] }
			}
			return found
		}
		let controller = EditorWindowController(session: session, manager: self)
		guard let window = controller.window else { return }
		session.markdownEditor = window.initialFirstResponder as? NSTextView
		let destination = parent?.window ?? controllers.first?.window
		controllers.append(controller)
		refreshWindowTitles()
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

	func windowTitles(for session: EditorSession) -> DocumentWindowTitles {
		store.windowTitles(for: session, among: controllers.map(\.session))
	}

	private func refreshWindowTitles() {
		let groups = Dictionary(grouping: controllers.map(\.session), by: \.title)
		for editor in controllers {
			let session = editor.session
			let titles = store.windowTitles(for: session, among: groups[session.title] ?? [])
			editor.updateTitle(titles.editor)
		}
		for preview in previews { preview.updateTitle() }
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
		refreshWindowTitles()
	}
}
