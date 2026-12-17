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
    let editors: EditorWindowManager
    private var active: EditorSession? {
        guard let session = editors.active, session.sheet == nil else { return nil }
        return session
    }
    @FocusedValue(\.library) private var library
    @FocusedValue(\.movingDocument) private var movingDocument

    private var store: DocumentStore? {
        guard editors.active == nil, let library, !library.working, !library.disconnected, library.sheet == nil else { return nil }
        return library
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Document...") {
                if let active { active.present(.document, inRender: editors.renderActive) }
                else if let store { store.sheet = .document(store.directory) }
            }
            .keyboardShortcut("n").disabled(store == nil && active == nil)
            Button("New Folder...") {
                if let store { store.sheet = .folder(store.directory) }
            }
            .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(store == nil)
        }
        // Resolve the key window at invocation, even during a change of scene.
        // performClose still consults the editor's save delegate.
        CommandGroup(replacing: .saveItem) {
            Button("Close") {
                guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
                      window.attachedSheet == nil, window.styleMask.contains(.closable) else { return }
                window.performClose(nil)
            }
            .keyboardShortcut("w")
            Button("Close All") {
                let windows = NSApp.windows.filter {
                    $0.isMainWindow || $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized || $0.tabGroup != nil)
                }
                for window in windows where window.styleMask.contains(.closable) && window.attachedSheet == nil {
                    window.performClose(nil)
                }
            }
            .keyboardShortcut("w", modifiers: [.command, .option])
            Divider()
            Button("Save") { active?.save() }
                .keyboardShortcut("s").disabled(active == nil)
            if let active {
                Button("Rename...") { active.present(.rename, inRender: editors.renderActive) }
                Button("Duplicate") { editors.store.duplicate(active.url, from: active) }
            } else if let store {
                if let url = store.selected {
                    Button("Rename...") { store.sheet = .rename(url) }
                    Button("Duplicate") { store.duplicate(url) }
                    if movingDocument == url {
                        DocumentMovementActions(store: store, url: url, files: store.visible, shortcuts: true)
                    }
                    Button("Move To...") { store.sheet = .move(url) }
                        .keyboardShortcut(movingDocument == url ? KeyboardShortcut("m", modifiers: [.command, .shift]) : nil)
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
            Button("Word Count") {
                if let active { active.present(.wordCount, inRender: editors.renderActive) }
                else if let store, let url = store.selected { store.sheet = .wordCount(url) }
            }
            .disabled(active == nil && store?.selected == nil)
            Button("Export...") {
                if let active { active.present(.export, inRender: editors.renderActive) }
                else if let store, let url = store.selected { store.sheet = .export(url) }
            }
            .keyboardShortcut("e").disabled(active == nil && store?.selected == nil)
        }
    }
}

// The first format is a byte-for-byte copy of the saved Markdown source.
struct ExportSheet: View {
    let store: DocumentStore
    let url: URL
    var owner: EditorSession? = nil
    @Environment(\.dismiss) private var dismiss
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
        guard !store.disconnected, let window = NSApp.keyWindow else { return }
        if !store.flush(url) {
            if owner == nil { dismiss() }
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = url.lastPathComponent
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.beginSheetModal(for: window) { result in
            guard result == .OK, let target = panel.url else { return }
            do {
                try CoordinatedFileAccess.read(url).write(to: target, options: .atomic)
                dismiss()
            } catch {
                let message = "Could not export \(url.libraryTitle). Choose another destination. \(error.localizedDescription)"
                if let owner { owner.failure = message } else { store.failure = message }
            }
        }
    }
}
