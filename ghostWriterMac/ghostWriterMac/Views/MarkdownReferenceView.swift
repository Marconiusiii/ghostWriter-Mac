import SwiftUI

struct MarkdownReferenceView: View {
    @State private var topic = MarkdownReference.paragraphs

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: GhostSpace.section) {
                Text("Topics").ghostHeading()
                Picker("Topics", selection: $topic) {
                    ForEach(MarkdownReference.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .ghostControl()
            }
            .fixedSize()
            .padding(GhostSpace.margin)
            .frame(minWidth: GhostSize.referenceTopicMinimum, maxHeight: .infinity, alignment: .topLeading)
            .background(GhostPalette.panel)
            Divider()
            VStack(alignment: .leading, spacing: GhostSpace.section) {
                Text(topic.rawValue).ghostHeading()
                let pages = topic.pages
                if pages.count == 1, let page = pages.first {
                    content(page)
                } else {
                    TabView {
                        ForEach(pages) { page in
                            content(page)
                                .padding(GhostSpace.section)
                                .tabItem { Text(page.title) }
                        }
                    }
                    .accessibilityLabel(topic.rawValue)
                    .id(topic)
                }
            }
            .padding(GhostSpace.margin)
            .frame(minWidth: GhostSize.referenceContentMinimum, maxWidth: .infinity,
                   maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minHeight: GhostSize.windowHeight)
        .foregroundStyle(GhostPalette.text)
        .ghostPage()
    }

    private func content(_ page: MarkdownReference.Page) -> some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            ForEach(page.paragraphs, id: \.self) { paragraph in
                Text(verbatim: paragraph)
                    .font(GhostType.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(page.examples, id: \.label) { example in
                ReferenceExample(example: example)
                    .padding(GhostSpace.row)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GhostPalette.code, in: RoundedRectangle(cornerRadius: GhostSpace.small))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// Keep native text selection and the standard Copy menu for each example.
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
