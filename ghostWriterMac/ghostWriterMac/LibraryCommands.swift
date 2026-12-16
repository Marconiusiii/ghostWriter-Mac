import SwiftUI

struct LibraryActions: View {
    let store: DocumentStore
    let url: URL

    var body: some View {
        if url.hasDirectoryPath {
            Button("New Document") { store.sheet = .document(url) }
            Button("New Folder") { store.sheet = .folder(url) }
            Divider()
        }
        Button("Rename...") { store.sheet = .rename(url) }
        Button("Duplicate") { store.duplicate(url) }
        Button("Move To...") { store.sheet = .move(url) }
        if !url.hasDirectoryPath {
            Button("Export...") { store.sheet = .export(url) }
        }
        Divider()
        Button("Move to Trash", role: .destructive) { store.discard(url) }
    }
}

struct TrashActions: View {
    let store: DocumentStore
    let url: URL

    var body: some View {
        Button("Restore") { store.restore(url) }
        Button("Delete Permanently...", role: .destructive) { store.permanentDeletion = url }
    }
}

struct DocumentMetadataActions: View {
    let store: DocumentStore
    let url: URL

    var body: some View {
        let details = store.metadata.details(for: url)
        Button(details.pinAction) { store.metadata.togglePin(url) }
        Button(details.compilationAction) { store.metadata.toggleInclusion(url) }
    }
}
