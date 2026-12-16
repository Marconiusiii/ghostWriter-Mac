import AppKit
import Observation

@MainActor @Observable final class EditorWindowManager {
    let store: DocumentStore
    let settings: AppSettings
    private(set) var active: EditorSession?
    private(set) var renderActive = false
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
        let preview: RenderWindowController
        if let existing = previews.first(where: { $0.belongs(to: window) }) {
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
        guard renderActive, let active, active.sheet == nil else { return }
        controller(for: active)?.showEditor()
    }

    func activated(_ controller: EditorWindowController) {
        controllers.removeAll { $0 === controller }
        controllers.insert(controller, at: 0)
        renderActive = false
        active = controller.session
        if let window = controller.window {
            previews.first { $0.belongs(to: window) }?.followSelection()
        }
    }

    func activatedRender(_ session: EditorSession) {
        renderActive = true
        active = session
    }

    func resigned(_ session: EditorSession, render: Bool = false) {
        guard active === session, renderActive == render else { return }
        active = nil
        renderActive = false
    }

    func closed(_ controller: EditorWindowController) {
        resigned(controller.session)
        for preview in previews { preview.editorClosed(controller) }
        controllers.removeAll { $0 === controller }
        if !controller.session.closed { store.finish(controller.session) }
    }
}
