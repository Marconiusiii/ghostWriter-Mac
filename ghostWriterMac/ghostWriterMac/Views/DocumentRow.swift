import SwiftUI

struct DocumentRow: View {
    @Environment(AppSettings.self) private var settings
    let store: DocumentStore
    let url: URL

    var body: some View {
        let actions = store.metadata.details(for: url)
        let row = DocumentRowPresentation(
            document: store.document(for: url),
            details: actions,
            folder: store.location == .all ? store.folderName(url.deletingLastPathComponent()) : nil,
            fields: settings.fileListFields
        )
        Text(label(for: row))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ghostRow()
            .accessibilityLabel(Text(verbatim: row.accessibilityLabel))
            .accessibilityAction { store.open(url) }
            .accessibilityAction(named: Text(actions.pinAction)) { store.metadata.togglePin(url) }
            .accessibilityAction(named: Text(actions.compilationAction)) { store.metadata.toggleInclusion(url) }
    }

    private func label(for row: DocumentRowPresentation) -> AttributedString {
        var label = AttributedString(row.pinned ? "\(row.title), Pinned" : row.title)
        label.font = GhostType.documentTitle
        if !row.detail.isEmpty {
            var detail = AttributedString("\n" + row.detail)
            detail.font = GhostType.detail
            if store.selected != url { detail.foregroundColor = GhostPalette.secondary }
            label.append(detail)
        }
        return label
    }
}
