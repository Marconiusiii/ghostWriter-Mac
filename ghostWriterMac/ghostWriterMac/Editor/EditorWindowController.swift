import Carbon.HIToolbox
import SwiftUI

private final class EditorWindow: NSWindow {
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        if accepted, isKeyWindow {
            (windowController as? EditorWindowController)?.responderChanged()
        }
        return accepted
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        // Handle the shortcut before the menu can announce its command name.
        if event.type == .keyDown, modifiers == [.command, .option],
           event.charactersIgnoringModifiers == "/",
           let controller = windowController as? EditorWindowController,
           controller.readStatusBar() {
            return true
        }

        // Give document tabs precedence over AppKit's next-key-view behavior
        // only for the two tab shortcuts in a multi-document editor window.
        guard event.type == .keyDown, event.keyCode == kVK_Tab,
              modifiers == .control || modifiers == [.control, .shift],
              isKeyWindow, attachedSheet == nil, NSApp.modalWindow == nil,
              let group = tabGroup, group.windows.count > 1,
              let controller = windowController as? EditorWindowController,
              controller.session.sheet == nil,
              (firstResponder as? NSTextView)?.isFieldEditor != true,
              (firstResponder as? NSTextInputClient)?.hasMarkedText() != true else {
            return super.performKeyEquivalent(with: event)
        }

        if modifiers.contains(.shift) {
            selectPreviousTab(nil)
        } else {
            selectNextTab(nil)
        }
        // AppKit can restore a toolbar button as the tab's last responder.
        let destination = group.selectedWindow?.windowController as? EditorWindowController
        destination?.focusEditor()
        return true
    }
}

final class EditorWindowController: NSWindowController, NSWindowDelegate {
    let session: EditorSession
    private weak var manager: EditorWindowManager?
    let insertion: EditorInsertionController
    private let tools: EditorToolbar
    private let scroll = NSTextView.scrollableTextView()
    private let layout: EditorSplitViewController
    var wantsSplit = false
    var sharedDivider: CGFloat?
    var splitDocument: RenderDocument? { layout.document }
    var renderFocused: Bool {
        guard let view = window?.firstResponder as? NSView, let host = splitDocument?.host.view else { return false }
        return view.isDescendant(of: host)
    }

    @discardableResult
    func readStatusBar() -> Bool {
        guard let window, window.isKeyWindow, window.attachedSheet == nil,
              NSApp.modalWindow == nil, let manager, manager.active === session,
              session.sheet == nil, !session.closed, !manager.renderActive else { return false }
        let settings = manager.settings
        session.status.configure(visible: settings.statusBarEnabled, options: settings.statusOptions)
        session.status.read { [weak session, weak window, weak manager] message in
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) {
                guard let session, let window, window.isKeyWindow,
                      manager?.active === session, session.sheet == nil,
                      !session.closed, manager?.renderActive == false else { return }
                EditorAnnouncements.status(message, in: window)
            }
        }
        return true
    }

    func responderChanged() {
        manager?.paneChanged(self)
        tools.updateInsert(in: window?.toolbar)
        window?.toolbar?.validateVisibleItems()
    }

    init(session: EditorSession, manager: EditorWindowManager) {
        self.session = session
        self.manager = manager
        insertion = EditorInsertionController(text: scroll.documentView as? NSTextView, session: session,
                                              settings: manager.settings)
        tools = EditorToolbar(session: session, store: manager.store, settings: manager.settings, insertion: insertion)
        let editor = EditorView(session: session, store: manager.store, scroll: scroll)
            .ghostTheme(manager.settings)
        let host = NSHostingController(rootView: editor)
        host.sizingOptions = []
        layout = EditorSplitViewController(editor: host)
        let window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: GhostSize.editorWidth,
                                                   height: GhostSize.defaultHeight),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingIdentifier = "ghostWriter.editors"
        window.contentMinSize = NSSize(width: GhostSize.editor, height: GhostSize.windowHeight)
        window.contentViewController = layout
        window.toolbar = tools.makeToolbar()
        window.setContentSize(NSSize(width: GhostSize.editorWidth, height: GhostSize.defaultHeight))
        host.view.layoutSubtreeIfNeeded()
        window.initialFirstResponder = scroll.documentView
        window.delegate = self
        session.render.presentWindow = { [weak self] in
            guard let self else { return }
            self.manager?.showPreview(for: self)
        }
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func updateTitle() {
        window?.representedURL = session.url
        window?.title = "\(session.url.libraryTitle) Editor"
        manager?.updatePreviewTitle(for: session)
    }

    func showEditor() {
        guard let window, !session.closed else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.tabGroup?.selectedWindow = window
        window.makeKeyAndOrderFront(nil)
        focusEditor()
    }

    func focusEditor() {
        if let window, window.isKeyWindow, window.attachedSheet == nil,
           !session.closed, !session.cloudDisconnected, session.sheet == nil,
           let text = scroll.documentView, text.acceptsFirstResponder, window.firstResponder !== text {
            window.makeFirstResponder(text)
        }
    }

    func showSplit(transferring document: RenderDocument? = nil) {
        guard let window, let manager, !session.closed, splitDocument == nil else { return }
        wantsSplit = true
        let content = document ?? RenderDocument(session: session, manager: manager)
        layout.show(content, in: window)
        session.render.openSplit(session, store: manager.store, settings: manager.settings,
                                 fontSize: NSFont.preferredFont(forTextStyle: .body).pointSize)
        focusEditor()
    }

    func hideSplit() {
        wantsSplit = false
        sharedDivider = nil
        guard let window, splitDocument != nil else { return }
        layout.hide(in: window)
        session.render.closePreview()
        focusEditor()
    }

    func focusRender() {
        guard let surface = splitDocument?.surface, window?.isKeyWindow == true else { return }
        if surface.web?.window === window {
            surface.focus()
        } else {
            surface.focusOnLoad = true
        }
    }

    override func newWindowForTab(_ sender: Any?) {
        guard session.sheet == nil else { return }
        session.sheet = .newTab
    }

    func windowDidBecomeKey(_ notification: Notification) {
        window?.labelNativeToolbar("Editor")
        tools.updateInsert(in: window?.toolbar)
        manager?.activated(self)
        if let sharedDivider {
            layout.applyDividerFraction(sharedDivider)
            self.sharedDivider = nil
        }
        if manager?.store.storage.cloud == true { session.checkForExternalChanges() }
    }
    func windowDidResignKey(_ notification: Notification) {
        insertion.resigned()
        if let fraction = layout.dividerFraction, let group = window?.tabGroup {
            for sibling in group.windows where sibling !== window {
                (sibling.windowController as? EditorWindowController)?.sharedDivider = fraction
            }
        }
        splitDocument?.surface.focusOnLoad = false
        manager?.resigned(session)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        session.save()
    }

    func windowWillClose(_ notification: Notification) {
        session.render.presentWindow = nil
        manager?.closed(self)
    }
}
