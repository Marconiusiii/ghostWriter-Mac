import SwiftUI

// The editor owns the document. Its preview has a separate window lifetime.
final class RenderWindowController: NSWindowController, NSWindowDelegate {
    private let session: EditorSession
    private weak var manager: EditorWindowManager?
    var onClose: (() -> Void)?

    init(session: EditorSession, manager: EditorWindowManager) {
        self.session = session
        self.manager = manager
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: GhostSize.editorWidth,
                                                   height: GhostSize.defaultHeight),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentMinSize = NSSize(width: GhostSize.editor, height: GhostSize.windowHeight)
        let content = RenderWindowContent(session: session, store: manager.store)
            .ghostTheme(manager.settings)
        let host = NSHostingController(rootView: content)
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(NSSize(width: GhostSize.editorWidth, height: GhostSize.defaultHeight))
        window.delegate = self
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func updateTitle() {
        window?.title = "\(session.url.libraryTitle) Render View"
    }

    func windowDidBecomeKey(_ notification: Notification) {
        manager?.activatedRender(session)
    }

    func windowDidResignKey(_ notification: Notification) {
        manager?.resigned(session, render: true)
    }

    func windowWillClose(_ notification: Notification) {
        manager?.resigned(session, render: true)
        session.render.closePreview()
        onClose?()
    }
}

private struct RenderWindowContent: View {
    @Environment(AppSettings.self) private var settings
    let session: EditorSession
    let store: DocumentStore

    var body: some View {
        let style = store.metadata.details(for: session.url).style ?? settings.defaultStyle
        if let page = session.render.page {
            RenderedDocumentView(page: page, zoom: settings.renderZoom)
                .documentPresentation(session, store: store, inRender: true)
                .onChange(of: settings.liveRendering) { _, enabled in
                    if enabled { session.render.scheduleUpdate(session) }
                    else { session.render.cancelUpdate() }
                }
                .onChange(of: session.sheet == nil) { _, dismissed in
                    if dismissed { session.render.scheduleUpdate(session) }
                }
                .onChange(of: style) { _, _ in
                    session.renderDocument(store: store, settings: settings, explicit: false)
                }
        }
    }
}
