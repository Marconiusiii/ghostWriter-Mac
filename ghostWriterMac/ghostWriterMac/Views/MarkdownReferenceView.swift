import SwiftUI

struct MarkdownReferenceView: View {
    @State private var selection: MarkdownReference? = .paragraphs

    var body: some View {
        HSplitView {
            List(MarkdownReference.allCases, selection: $selection) { topic in
                Text(topic.rawValue).ghostRow()
            }
            .listStyle(.sidebar)
            .ghostList("Topics")
            .frame(minWidth: GhostSize.referenceTopicMinimum, idealWidth: GhostSize.sidebar,
                   maxWidth: GhostSize.list)
            content(selection ?? .paragraphs)
                .frame(minWidth: GhostSize.referenceContentMinimum)
        }
        .accessibilityLabel("Markdown Reference")
        .frame(minHeight: GhostSize.windowHeight)
    }

    private func content(_ topic: MarkdownReference) -> some View {
        ViewThatFits(in: .vertical) {
            topicBody(topic)
            ScrollView {
                topicBody(topic)
            }
            .accessibilityLabel(topic.rawValue)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ghostPage()
        .id(topic)
    }

    private func topicBody(_ topic: MarkdownReference) -> some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text(topic.rawValue).ghostHeading()
            ForEach(topic.paragraphs, id: \.self) { paragraph in
                Text(verbatim: paragraph)
                    .font(GhostType.body)
                    .foregroundStyle(GhostPalette.text)
            }
            ForEach(topic.examples, id: \.label) { example in
                ReferenceExample(example: example)
                    .padding(GhostSpace.row)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GhostPalette.code, in: RoundedRectangle(cornerRadius: GhostSpace.small))
            }
        }
        .padding(GhostSpace.margin)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// A native selectable text view gives keyboard users a selection and the
// standard Copy menu. The pane handles any overflow.
private struct ReferenceExample: NSViewRepresentable {
    let example: MarkdownReference.Example

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView()
        view.isRichText = false
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.string = example.source
        view.setAccessibilityLabel(example.label)
        view.font = GhostType.syntax
        view.textColor = GhostPalette.ink
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        if view.string != example.source { view.string = example.source }
        if view.accessibilityLabel() != example.label {
            view.setAccessibilityLabel(example.label)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        guard let container = nsView.textContainer, let layout = nsView.layoutManager else { return nil }
        let width = proposal.width ?? GhostSize.referenceContentMinimum
        container.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
    }
}
