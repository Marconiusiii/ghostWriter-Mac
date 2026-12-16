import AppKit
import Observation

@MainActor @Observable final class EditorWindowManager {
    let store: DocumentStore
    let settings: AppSettings
    private(set) var active: EditorSession?
    private(set) var renderActive = false
    @ObservationIgnored private var controllers: [EditorWindowController] = []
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

    func showEditor() {
        guard renderActive, let active, active.sheet == nil else { return }
        controller(for: active)?.showEditor()
    }

    func activated(_ controller: EditorWindowController) {
        controllers.removeAll { $0 === controller }
        controllers.insert(controller, at: 0)
        renderActive = false
        active = controller.session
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
        controllers.removeAll { $0 === controller }
        if !controller.session.closed { store.finish(controller.session) }
    }
}
