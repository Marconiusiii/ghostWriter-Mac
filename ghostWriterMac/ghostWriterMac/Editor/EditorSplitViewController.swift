import AppKit

private final class ThemedSplitView: NSSplitView {
    override var dividerColor: NSColor { NSColor(resource: .ghostBorder) }
    override var dividerThickness: CGFloat { GhostSize.splitDivider }
}

// Keep the editor's hosting controller alive across presentation changes.
// Only add a split view to the hierarchy while both panes are present.
final class EditorSplitViewController: NSViewController, NSSplitViewDelegate {
    private let editor: NSViewController
    private var split: NSSplitView?
    private(set) var document: RenderDocument?

    init(editor: NSViewController) {
        self.editor = editor
        super.init(nibName: nil, bundle: nil)
        addChild(editor)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: GhostSize.editorWidth, height: GhostSize.defaultHeight))
        installEditor()
    }

    private func installEditor() {
        editor.view.frame = view.bounds
        editor.view.autoresizingMask = [.width, .height]
        view.addSubview(editor.view)
    }

    func show(_ document: RenderDocument, in window: NSWindow) {
        guard split == nil else { return }
        self.document = document
        addChild(document.host)
        let divider = ThemedSplitView(frame: view.bounds)
        divider.isVertical = true
        divider.dividerStyle = .thin
        divider.autoresizingMask = [.width, .height]
        divider.setAccessibilityLabel("Editor and Render View")
        let minimum = GhostSize.editor * 2 + divider.dividerThickness
        window.contentMinSize.width = minimum
        if view.bounds.width < minimum {
            window.setContentSize(NSSize(width: minimum, height: view.bounds.height))
        }
        divider.frame = view.bounds
        let half = (divider.bounds.width - divider.dividerThickness) / 2
        editor.view.removeFromSuperview()
        editor.view.frame = NSRect(x: 0, y: 0, width: half, height: divider.bounds.height)
        document.host.view.frame = editor.view.frame.offsetBy(dx: half + divider.dividerThickness, dy: 0)
        divider.addArrangedSubview(editor.view)
        divider.addArrangedSubview(document.host.view)
        divider.delegate = self
        split = divider
        view.addSubview(divider)
        divider.autosaveName = "ghostWriter.EditorAndRender"
        divider.adjustSubviews()
    }

    var dividerFraction: CGFloat? {
        guard let split, split.bounds.width > split.dividerThickness else { return nil }
        return editor.view.frame.width / (split.bounds.width - split.dividerThickness)
    }

    func applyDividerFraction(_ fraction: CGFloat) {
        guard let split else { return }
        let width = split.bounds.width - split.dividerThickness
        guard width >= 2 * GhostSize.editor else { return }
        let position = max(GhostSize.editor, min(width - GhostSize.editor, width * fraction))
        if abs(editor.view.frame.width - position) >= 0.5 {
            split.setPosition(position, ofDividerAt: 0)
        }
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        // AppKit's proportional window resizing can exceed the drag limits.
        if let fraction = dividerFraction { applyDividerFraction(fraction) }
    }

    func hide(in window: NSWindow) {
        guard let split, let document else { return }
        split.delegate = nil
        split.removeFromSuperview()
        editor.view.removeFromSuperview()
        document.host.view.removeFromSuperview()
        document.host.removeFromParent()
        self.split = nil
        self.document = nil
        window.contentMinSize.width = GhostSize.editor
        installEditor()
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        max(proposedMinimumPosition, GhostSize.editor)
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        min(proposedMaximumPosition, splitView.bounds.width - splitView.dividerThickness - GhostSize.editor)
    }
}
