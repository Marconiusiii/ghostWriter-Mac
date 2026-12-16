import SwiftUI

final class EditorWindowController: NSWindowController, NSWindowDelegate {
    let session: EditorSession
    private weak var manager: EditorWindowManager?
    private let tools: EditorToolbar

    init(session: EditorSession, manager: EditorWindowManager) {
        self.session = session
        self.manager = manager
        tools = EditorToolbar(session: session, store: manager.store, settings: manager.settings)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: GhostSize.editorWidth,
                                                   height: GhostSize.defaultHeight),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingIdentifier = "ghostWriter.editors"
        window.contentMinSize = NSSize(width: GhostSize.editor, height: GhostSize.windowHeight)
        let scroll = NSTextView.scrollableTextView()
        let editor = EditorView(session: session, store: manager.store, scroll: scroll)
            .ghostTheme(manager.settings)
        let host = NSHostingController(rootView: editor)
        host.sizingOptions = []
        window.contentViewController = host
        window.toolbar = tools.makeToolbar()
        window.setContentSize(NSSize(width: GhostSize.editorWidth, height: GhostSize.defaultHeight))
        host.view.layoutSubtreeIfNeeded()
        window.initialFirstResponder = scroll.documentView
        window.delegate = self
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func updateTitle() {
        window?.title = session.url.libraryTitle
        window?.representedURL = session.url
    }

    override func newWindowForTab(_ sender: Any?) {
        guard session.sheet == nil else { return }
        session.sheet = .newTab
    }

    func windowDidBecomeKey(_ notification: Notification) {
        manager?.activated(self)
        if manager?.store.storage.cloud == true { session.checkForExternalChanges() }
    }
    func windowDidResignKey(_ notification: Notification) { manager?.resigned(session) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        session.save()
    }

    func windowWillClose(_ notification: Notification) {
        manager?.closed(self)
    }
}
