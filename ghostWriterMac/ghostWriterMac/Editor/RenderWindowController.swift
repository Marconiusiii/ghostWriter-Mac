import SwiftUI

// One window per native tab group. Only the selected document is mounted.
final class RenderWindowController: NSWindowController, NSWindowDelegate {
    private(set) var session: EditorSession
    private weak var manager: EditorWindowManager?
    private weak var group: NSWindowTabGroup?
    private weak var editorWindow: NSWindow?
    private var selection: NSKeyValueObservation?
    private var documents: [UUID: RenderDocument] = [:]
    private weak var mountedView: NSView?
    var currentSurface: RenderSurface? { documents[session.id]?.surface }

    init(editor: EditorWindowController, manager: EditorWindowManager) {
        session = editor.session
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
        display(editor, explicit: true)
        window.setContentSize(NSSize(width: GhostSize.editorWidth, height: GhostSize.defaultHeight))
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func belongs(to window: NSWindow) -> Bool {
        if editorWindow === window { observeGroup(window.tabGroup) }
        return editorWindow === window || (group != nil && window.tabGroup === group)
    }

    private func observeGroup(_ current: NSWindowTabGroup?) {
        guard group !== current else { return }
        group = current
        selection = current?.observe(\.selectedWindow) { [weak self] _, _ in
            // Let AppKit finish updating the group before reading its selection.
            Task { @MainActor [weak self] in self?.followSelection() }
        }
    }

    func followSelection() {
        guard manager?.settings.liveRendering == true,
              let editor = group?.selectedWindow?.windowController as? EditorWindowController,
              editor.session !== session else { return }
        display(editor, explicit: false)
    }

    func display(_ editor: EditorWindowController, explicit: Bool) {
        guard let manager, let window, !editor.session.closed else { return }
        manager.transferPreview(of: editor.session, to: self)
        editorWindow = editor.window
        observeGroup(editorWindow?.tabGroup)
        if session !== editor.session {
            window.initialFirstResponder = nil
            session.render.suspendPreview()
            session = editor.session
        }
        if !explicit {
            session.render.followTab(session, store: manager.store, settings: manager.settings,
                                     fontSize: NSFont.preferredFont(forTextStyle: .body).pointSize)
        }
        if documents[session.id] == nil {
            let document = RenderDocument(session: session, manager: manager)
            document.surface.followSelection = { [weak self] in self?.followSelection() }
            documents[session.id] = document
        }
        if let host = documents[session.id]?.host, let content = window.contentView,
           mountedView !== host.view {
            // Keep AppKit's content view in place. A new host has no intrinsic
            // size while its page is parsing and must not resize the window.
            mountedView?.removeFromSuperview()
            host.view.frame = content.bounds
            host.view.autoresizingMask = [.width, .height]
            content.addSubview(host.view)
            mountedView = host.view
            window.initialFirstResponder = documents[session.id]?.surface.web
        }
        updateTitle()
        if window.isKeyWindow { manager.activatedRender(session) }
    }

    func takeDocuments() -> [UUID: RenderDocument] {
        selection = nil
        group = nil
        mountedView?.removeFromSuperview()
        let transferred = documents
        documents.removeAll()
        for document in transferred.values {
            document.surface.followSelection = nil
        }
        close()
        return transferred
    }

    // A detached tab can acquire its own preview. The old window must no
    // longer own its cached view or cancel its work when that window closes.
    func releaseDocument(_ document: EditorSession) {
        guard documents.removeValue(forKey: document.id) != nil else { return }
        if session === document { close() }
    }

    func editorClosed(_ editor: EditorWindowController) {
        documents[editor.session.id] = nil
        guard editor.session === session else { return }
        let remaining = group?.windows.compactMap { $0.windowController as? EditorWindowController }
            .filter { $0 !== editor && !$0.session.closed } ?? []
        if manager?.settings.liveRendering == true, let next = remaining.first(where: {
            $0.window === group?.selectedWindow
        }) ?? remaining.first {
            display(next, explicit: false)
        } else {
            close()
        }
    }

    func updateTitle() {
        window?.title = "\(session.url.libraryTitle) Render View"
    }

    func windowDidBecomeKey(_ notification: Notification) {
        manager?.activatedRender(session)
        // A cached page has already finished navigation. Reuse the same native
        // responder as a fresh load when the user activates the Render window.
        if let window, window.firstResponder === window, window.attachedSheet == nil,
           let initial = window.initialFirstResponder, initial.window === window,
           initial.acceptsFirstResponder {
            window.makeFirstResponder(initial)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        manager?.resigned(session, render: true)
    }

    func windowWillClose(_ notification: Notification) {
        manager?.resigned(session, render: true)
        selection = nil
        group = nil
        for document in documents.values { document.session.render.closePreview() }
        documents.removeAll()
        manager?.closedPreview(self)
    }
}

// The same hosting controller and WebKit document can move between presentations.
final class RenderDocument {
    let session: EditorSession
    let host: NSViewController
    let surface = RenderSurface()

    init(session: EditorSession, manager: EditorWindowManager) {
        self.session = session
        let content = RenderWindowContent(session: session, store: manager.store, surface: surface)
            .ghostTheme(manager.settings)
        let host = NSHostingController(rootView: content)
        host.sizingOptions = []
        self.host = host
    }
}

private struct RenderWindowContent: View {
    @Environment(AppSettings.self) private var settings
    let session: EditorSession
    let store: DocumentStore
    let surface: RenderSurface

    var body: some View {
        @Bindable var surface = surface
        let style = store.metadata.details(for: session.url).style ?? settings.defaultStyle
        if let page = session.render.page {
            RenderedDocumentView(page: page, zoom: settings.renderZoom, surface: surface)
                .documentPresentation(session, store: store, inRender: true)
                .sheet(isPresented: $surface.showFind, onDismiss: surface.finishFind) {
                    RenderFindSheet(surface: surface)
                }
                .alert("No matches found.", isPresented: $surface.noMatches) {
                    Button("OK") {}
                }
                .onChange(of: settings.liveRendering) { _, enabled in
                    guard session.render.attached else { return }
                    if enabled {
                        surface.followSelection?()
                        session.render.scheduleUpdate(session)
                    } else { session.render.cancelUpdate() }
                }
                .onChange(of: session.sheet == nil) { _, dismissed in
                    if dismissed { session.render.scheduleUpdate(session) }
                }
                .onChange(of: style) { _, _ in
                    guard session.render.attached else { return }
                    session.renderDocument(store: store, settings: settings, explicit: false)
                }
        }
    }
}
