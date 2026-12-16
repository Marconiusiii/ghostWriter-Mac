import Carbon.HIToolbox
import SwiftUI

private final class EditorWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Give document tabs precedence over AppKit's next-key-view behavior
        // only for the two tab shortcuts in a multi-document editor window.
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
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
    private let tools: EditorToolbar
    private let scroll = NSTextView.scrollableTextView()
    private var preview: RenderWindowController?

    init(session: EditorSession, manager: EditorWindowManager) {
        self.session = session
        self.manager = manager
        tools = EditorToolbar(session: session, store: manager.store, settings: manager.settings)
        let window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: GhostSize.editorWidth,
                                                   height: GhostSize.defaultHeight),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingIdentifier = "ghostWriter.editors"
        window.contentMinSize = NSSize(width: GhostSize.editor, height: GhostSize.windowHeight)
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
        session.render.presentWindow = { [weak self] in self?.showPreview() }
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func updateTitle() {
        window?.representedURL = session.url
        window?.title = "\(session.url.libraryTitle) Editor"
        preview?.updateTitle()
    }

    func showEditor() {
        guard let window, !session.closed else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.tabGroup?.selectedWindow = window
        window.makeKeyAndOrderFront(nil)
        focusEditor()
    }

    fileprivate func focusEditor() {
        if let window, window.isKeyWindow, window.attachedSheet == nil,
           !session.closed, !session.cloudDisconnected, session.sheet == nil,
           let text = scroll.documentView, text.acceptsFirstResponder, window.firstResponder !== text {
            window.makeFirstResponder(text)
        }
    }

    private func showPreview() {
        guard let manager, !session.closed else { return }
        if preview == nil {
            let controller = RenderWindowController(session: session, manager: manager)
            controller.onClose = { [weak self] in self?.preview = nil }
            preview = controller
            if let frame = window?.frame {
                preview?.window?.cascadeTopLeft(from: NSPoint(x: frame.minX + GhostSpace.margin,
                                                               y: frame.maxY - GhostSpace.margin))
            }
        }
        guard let target = preview?.window else { return }
        if target.isMiniaturized { target.deminiaturize(nil) }
        target.makeKeyAndOrderFront(nil)
    }

    override func newWindowForTab(_ sender: Any?) {
        guard session.sheet == nil else { return }
        session.sheet = .newTab
    }

    func windowDidBecomeKey(_ notification: Notification) {
        window?.labelNativeToolbar("Editor")
        manager?.activated(self)
        if manager?.store.storage.cloud == true { session.checkForExternalChanges() }
    }
    func windowDidResignKey(_ notification: Notification) { manager?.resigned(session) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        session.save()
    }

    func windowWillClose(_ notification: Notification) {
        session.render.presentWindow = nil
        preview?.close()
        manager?.closed(self)
    }
}
