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
        if url.hasDirectoryPath { Button("Move To...") { store.sheet = .move(url) } }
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

private struct MovingDocumentKey: FocusedValueKey {
    typealias Value = URL
}

extension FocusedValues {
    var movingDocument: URL? {
        get { self[MovingDocumentKey.self] }
        set { self[MovingDocumentKey.self] = newValue }
    }
}

struct DocumentMovementActions: View {
    let store: DocumentStore
    let url: URL
    let files: [URL]
    var shortcuts = false

    @ViewBuilder var body: some View {
        if store.canReorder, let index = files.firstIndex(of: url) {
            let pinned = store.metadata.details(for: url).pinned
            let up = index > 0 && store.metadata.details(for: files[index - 1]).pinned == pinned
            let down = index + 1 < files.count && store.metadata.details(for: files[index + 1]).pinned == pinned
            if up { action(.up, .upArrow) }
            if down { action(.down, .downArrow) }
            if up { action(.top, .upArrow, end: true) }
            if down { action(.bottom, .downArrow, end: true) }
        }
    }

    private func action(_ step: DocumentStep, _ key: KeyEquivalent, end: Bool = false) -> some View {
        // The list handles single steps directly to avoid speaking a menu
        // command name before the neighboring document's name.
        Button(step.rawValue) { store.move(url, step: step) }
            .keyboardShortcut(shortcuts && end ? KeyboardShortcut(key, modifiers: [.command, .control, .shift]) : nil)
    }
}
