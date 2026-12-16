import SwiftUI

struct MarkdownTextView: NSViewRepresentable {
    let buffer: EditorDocumentBuffer
    let store: DocumentStore
    let zoom: Int

    func makeCoordinator() -> Coordinator { Coordinator(buffer: buffer, store: store) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let text = scroll.documentView as? NSTextView else { return scroll }
        scroll.setAccessibilityLabel("Markdown Editor")
        text.setAccessibilityLabel("Markdown Source")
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
        let buffer = coordinator.buffer
        if coordinator.store.buffer === buffer {
            if buffer.dirty { buffer.text = text.string }
            buffer.readText = nil
            coordinator.store.save()
        }
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        // SwiftUI recreates this view only when switching document buffers.
        // Leave AppKit in charge of selection, marked text and undo.
        guard let text = scroll.documentView as? NSTextView else { return }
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
        let buffer: EditorDocumentBuffer
        let store: DocumentStore

        init(buffer: EditorDocumentBuffer, store: DocumentStore) {
            self.buffer = buffer
            self.store = store
        }

        func textDidChange(_ notification: Notification) {
            guard let text = notification.object as? NSTextView, store.buffer === buffer else { return }
            buffer.dirty = true
            buffer.selection = text.selectedRange()
            store.changed()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let text = notification.object as? NSTextView, store.buffer === buffer,
                  !text.hasMarkedText() else { return }
            buffer.selection = text.selectedRange()
            store.changed()
        }
    }
}
