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

            let topic = selection ?? .paragraphs
            VStack(alignment: .leading, spacing: GhostSpace.section) {
                Text(topic.rawValue).ghostHeading()
                let pages = topic.pages
                if pages.count == 1, let page = pages.first {
                    content(page)
                } else {
                    ReferenceTabs(pages: pages)
                        .id(topic)
                }
            }
            .padding(GhostSpace.margin)
            .frame(minWidth: GhostSize.referenceContentMinimum, maxWidth: .infinity,
                   maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(GhostPalette.text)
            .ghostPage()
        }
        .frame(minHeight: GhostSize.windowHeight)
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

// Keep the labels and examples directly in each AppKit page. Hosting a SwiftUI
// view inside each tab adds groups between the tab buttons and the content.
private struct ReferenceTabs: NSViewRepresentable {
    let pages: [MarkdownReference.Page]

    func makeNSView(context: Context) -> NSTabView {
        let tabs = NSTabView()
        for page in pages {
            let item = NSTabViewItem(identifier: page.id)
            item.label = page.title
            item.view = content(page)
            tabs.addTabViewItem(item)
        }
        return tabs
    }

    // Pages are immutable. Changing topics creates a new tab view via .id(topic).
    func updateNSView(_ tabs: NSTabView, context: Context) {}

    private func content(_ page: MarkdownReference.Page) -> NSView {
        let container = NSView()
        var top = container.topAnchor
        func append(_ view: NSView) {
            container.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: top, constant: GhostSpace.section),
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: GhostSpace.section),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -GhostSpace.section)
            ])
            top = view.bottomAnchor
        }

        for paragraph in page.paragraphs {
            let label = NSTextField(wrappingLabelWithString: paragraph)
            label.font = .preferredFont(forTextStyle: .body)
            label.textColor = GhostPalette.ink
            append(label)
        }
        for example in page.examples {
            let view = ReferenceExample(example: example).makeTextView()
            view.textContainerInset = NSSize(width: GhostSpace.row, height: GhostSpace.row)
            view.drawsBackground = true
            view.backgroundColor = NSColor(GhostPalette.code)
            view.wantsLayer = true
            view.layer?.cornerRadius = GhostSpace.small
            append(view)
            let width = GhostSize.referenceContentMinimum - 2 * (GhostSpace.margin + GhostSpace.section + GhostSpace.row)
            let height = ReferenceExample.textSize(view, width: width).height + 2 * GhostSpace.row
            view.heightAnchor.constraint(equalToConstant: height).isActive = true
            view.textContainer?.widthTracksTextView = true
        }
        return container
    }
}

// Keep native text selection and the standard Copy menu for each example.
private struct ReferenceExample: NSViewRepresentable {
    let example: MarkdownReference.Example

    func makeNSView(context: Context) -> NSTextView {
        makeTextView()
    }

    func makeTextView() -> NSTextView {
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
        Self.textSize(nsView, width: proposal.width ?? GhostSize.referenceContentMinimum)
    }

    static func textSize(_ nsView: NSTextView, width: CGFloat) -> CGSize {
        guard let container = nsView.textContainer, let layout = nsView.layoutManager else { return .zero }
        container.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
    }
}
