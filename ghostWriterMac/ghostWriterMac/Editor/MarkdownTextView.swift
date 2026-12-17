import SwiftUI

struct MarkdownTextView: NSViewRepresentable {
    let session: EditorSession
    let scroll: NSScrollView
    private var buffer: EditorDocumentBuffer { session.buffer }
    let zoom: Int

    func makeCoordinator() -> Coordinator { Coordinator(session: session) }

    func makeNSView(context: Context) -> NSScrollView {
        guard let text = scroll.documentView as? NSTextView else { return scroll }
        scroll.setAccessibilityLabel("Document Content")
        text.setAccessibilityLabel("Markdown Editor")
        text.isRichText = false
        text.importsGraphics = false
        text.allowsUndo = true
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.textContainerInset = GhostSize.inset
        text.string = buffer.text
        applyTheme(to: text, in: scroll)
        text.setSelectedRange(buffer.selection)
        text.scrollRangeToVisible(buffer.selection)
        buffer.readText = { [weak text] in text?.string }
        text.delegate = context.coordinator
        session.headings.attach(text)
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        guard let text = scroll.documentView as? NSTextView else { return }
        coordinator.session.headings.detach()
        text.delegate = nil
        if !coordinator.session.closed {
            coordinator.session.save()
            coordinator.session.buffer.readText = nil
        }
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? NSTextView else { return }
        // Leave AppKit in charge of selection, marked text and undo.
        applyTheme(to: text, in: scroll)
    }

    private func applyTheme(to text: NSTextView, in scroll: NSScrollView) {
        let font = GhostType.editor(zoom: zoom)
        if text.font != font { text.font = font }
        if text.textColor != GhostPalette.ink { text.textColor = GhostPalette.ink }
        if text.backgroundColor != GhostPalette.editor { text.backgroundColor = GhostPalette.editor }
        if text.insertionPointColor != GhostPalette.insertion { text.insertionPointColor = GhostPalette.insertion }
        if scroll.backgroundColor != GhostPalette.editor { scroll.backgroundColor = GhostPalette.editor }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let session: EditorSession
        var buffer: EditorDocumentBuffer { session.buffer }

        init(session: EditorSession) { self.session = session }

        func textView(_ textView: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            let controller = textView.window?.windowController as? EditorWindowController
            controller?.insertion.extend(menu)
            return menu
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)),
                  let controller = textView.window?.windowController as? EditorWindowController else { return false }
            return controller.insertion.continueList()
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange,
                      replacementString: String?) -> Bool {
            let controller = textView.window?.windowController as? EditorWindowController
            controller?.insertion.willChange(range: range, replacement: replacementString)
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let text = notification.object as? NSTextView, !session.closed else { return }
            (text.window?.windowController as? EditorWindowController)?.insertion.changed()
            session.headings.invalidate()
            buffer.dirty = true
            buffer.selection = text.selectedRange()
            session.status.textChanged()
            session.changed()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let text = notification.object as? NSTextView, !session.closed,
                  !text.hasMarkedText() else { return }
            buffer.selection = text.selectedRange()
            session.status.selectionChanged()
            session.changed()
        }
    }
}
