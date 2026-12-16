import SwiftUI
import UniformTypeIdentifiers

private struct LibraryKey: FocusedValueKey {
    typealias Value = DocumentStore
}

extension FocusedValues {
    var library: DocumentStore? {
        get { self[LibraryKey.self] }
        set { self[LibraryKey.self] = newValue }
    }
}

struct FileCommands: Commands {
    @FocusedValue(\.library) private var library

    private var store: DocumentStore? {
        guard let library, library.sheet == nil else { return nil }
        return library
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Document...") {
                if let store { store.sheet = .document(store.directory) }
            }
            .keyboardShortcut("n").disabled(store == nil)
            Button("New Folder...") {
                if let store { store.sheet = .folder(store.directory) }
            }
            .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(store == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { store?.save() }
                .keyboardShortcut("s").disabled(store?.selected == nil)
            if let store {
                if let url = store.selected {
                    Button("Rename...") { store.sheet = .rename(url) }
                    Button("Duplicate") { store.duplicate(url) }
                    Button("Move To...") { store.sheet = .move(url) }
                    Button("Move to Trash", role: .destructive) { store.discard(url) }
                }
                if store.directory != store.root {
                    Menu("Folder") { FolderContextMenu(store: store, url: store.directory) }
                }
                if store.location == .deleted, let url = store.trashSelection {
                    TrashActions(store: store, url: url)
                }
            }
            Divider()
            Button("Export...") {
                if let store, let url = store.selected { store.sheet = .export(url) }
            }
            .keyboardShortcut("e").disabled(store?.selected == nil)
        }
    }
}

// The first format is a byte-for-byte copy of the saved Markdown source.
struct ExportSheet: View {
    let store: DocumentStore
    let url: URL
    @State private var format = "Markdown"

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Export \(url.libraryTitle)").ghostHeading()
            Picker("Format", selection: $format) { Text("Markdown").tag("Markdown") }
                .ghostControl()
            SheetButtons(action: "Export...") { export() }
        }
        .ghostSheet("Export")
    }

    private func export() {
        guard store.save(), let window = NSApp.keyWindow else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = url.lastPathComponent
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.beginSheetModal(for: window) { result in
            guard result == .OK, let target = panel.url else { return }
            do {
                try Data(contentsOf: url).write(to: target, options: .atomic)
                store.sheet = nil
            } catch {
                store.failure = "Could not export \(url.libraryTitle). Choose another destination. \(error.localizedDescription)"
            }
        }
    }
}
