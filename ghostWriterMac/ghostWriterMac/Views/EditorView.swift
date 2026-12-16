import SwiftUI

struct EditorView: View {
    @Environment(AppSettings.self) private var settings
    let store: DocumentStore

    var body: some View {
        if let buffer = store.buffer {
            MarkdownTextView(buffer: buffer, store: store, zoom: settings.zoom)
                .id(ObjectIdentifier(buffer))
        } else {
            ContentUnavailableView("No Document Selected", systemImage: "doc.text")
                .ghostPage()
        }
    }
}
