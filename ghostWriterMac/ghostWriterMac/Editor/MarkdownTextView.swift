import SwiftUI

struct MarkdownTextView: NSViewRepresentable {
    let session: EditorSession
    let scroll: NSScrollView
    private var buffer: EditorDocumentBuffer { session.buffer }
    let zoom: Int
    let appearance: EditorAppearance
    @Environment(\.colorScheme) private var scheme

    func makeCoordinator() -> Coordinator { Coordinator(session: session) }

    func makeNSView(context: Context) -> NSScrollView {
        guard let text = scroll.documentView as? NSTextView else { return scroll }
        scroll.setAccessibilityLabel("Document Content")
        text.setAccessibilityLabel("Markdown Editor")
        text.isRichText = false
        text.usesFontPanel = false
        text.importsGraphics = false
        text.allowsUndo = true
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.textContainerInset = GhostSize.inset
        text.string = buffer.text
        style.apply(to: text, in: scroll)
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
        if text.hasMarkedText() {
            context.coordinator.pendingStyle = style
        } else {
            context.coordinator.pendingStyle = nil
            style.apply(to: text, in: scroll)
        }
    }

    private var style: WritingStyle {
        WritingStyle(font: GhostType.editor(zoom: zoom, appearance: appearance),
                     colors: EditorTheme.resolve(scheme == .dark ? appearance.dark : appearance.light))
    }

    struct WritingStyle {
        let font: NSFont
        let colors: EditorTheme

        func apply(to text: NSTextView, in scroll: NSScrollView) {
            if text.font != font { text.font = font }
            if text.textColor != colors.text { text.textColor = colors.text }
            if text.backgroundColor != colors.background { text.backgroundColor = colors.background }
            if text.insertionPointColor != colors.insertion { text.insertionPointColor = colors.insertion }
            if scroll.backgroundColor != colors.background { scroll.backgroundColor = colors.background }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var pendingStyle: WritingStyle?
        private func finishComposition(in text: NSTextView) {
            guard let pendingStyle, !text.hasMarkedText(), let scroll = text.enclosingScrollView else { return }
            self.pendingStyle = nil
            pendingStyle.apply(to: text, in: scroll)
        }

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
            finishComposition(in: text)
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
            finishComposition(in: text)
            buffer.selection = text.selectedRange()
            session.status.selectionChanged()
            session.changed()
        }
    }
}
