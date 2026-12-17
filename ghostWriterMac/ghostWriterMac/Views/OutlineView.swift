import SwiftUI

struct OutlineView: View {
    let entries: [OutlineEntry]
    let choose: (Int) -> Void
    @FocusState private var listFocused: Bool
    @State private var selection: Int?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Document Outline").ghostHeading()
            if entries.isEmpty {
                ContentUnavailableView {
                    Label("No Headings", systemImage: "list.bullet.indent").ghostHeading()
                }
                .frame(height: GhostSize.sidebar)
            } else {
                List(entries.indices, id: \.self, selection: $selection) { index in
                    OutlineRow(entry: entries[index], highlighted: listFocused && selection == index)
                        .accessibilityAction { choose(index) }
                }
                .focused($listFocused)
                .ghostList("Headings")
                .frame(height: GhostSize.editor)
                .contextMenu(forSelectionType: Int.self) { _ in } primaryAction: { indices in
                    if let index = indices.first { choose(index) }
                }
            }
            HStack(spacing: GhostSpace.row) {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).ghostSecondary()
                if !entries.isEmpty {
                    Button("Go to Heading") {
                        if let selection { choose(selection) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .ghostPrimary()
                    .disabled(selection == nil)
                }
            }
        }
        .ghostSheet("Document Outline")
    }
}

private struct OutlineRow: View {
    let entry: OutlineEntry
    let highlighted: Bool

    var body: some View {
        HStack(spacing: GhostSpace.row) {
            Text(entry.title.isEmpty ? "Empty heading" : entry.title)
                .font(GhostType.documentTitle)
            Spacer(minLength: 0)
            Text("Level \(entry.level)").font(GhostType.detail)
        }
        .padding(.leading, CGFloat(entry.level - 1) * GhostSpace.section)
        .ghostRow()
        .foregroundStyle(highlighted ? Color(nsColor: .alternateSelectedControlTextColor) : GhostPalette.text)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.spokenLabel)
        .accessibilityAddTraits(.isHeader)
    }
}
