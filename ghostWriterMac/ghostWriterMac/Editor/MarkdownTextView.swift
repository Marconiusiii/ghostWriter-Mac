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
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        guard let text = scroll.documentView as? NSTextView else { return }
        text.delegate = nil
        if !coordinator.session.closed {
            coordinator.session.save()
            coordinator.session.buffer.readText = nil
        }
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        // Keep the same AppKit text storage, selection, scroll offset and undo stack.
        let hidden = session.render.isShowing
        guard let text = scroll.documentView as? NSTextView else { return }
        if scroll.isHidden != hidden {
            scroll.isHidden = hidden
            if !hidden, !session.closed, !session.cloudDisconnected, let window = scroll.window,
               window.isKeyWindow, window.attachedSheet == nil, text.acceptsFirstResponder {
                window.makeFirstResponder(text)
            }
        }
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

        func textDidChange(_ notification: Notification) {
            guard let text = notification.object as? NSTextView, !session.closed else { return }
            buffer.dirty = true
            buffer.selection = text.selectedRange()
            session.changed()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let text = notification.object as? NSTextView, !session.closed,
                  !text.hasMarkedText() else { return }
            buffer.selection = text.selectedRange()
            session.changed()
        }
    }
}
