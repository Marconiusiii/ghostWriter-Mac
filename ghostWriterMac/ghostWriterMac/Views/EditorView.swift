import SwiftUI

struct EditorView: View {
    @Environment(AppSettings.self) private var settings
    @Bindable var session: EditorSession
    let store: DocumentStore
    let scroll: NSScrollView

    var body: some View {
        MarkdownTextView(session: session, scroll: scroll, zoom: settings.zoom)
            .disabled(session.cloudDisconnected)
            .sheet(item: $session.sheet, onDismiss: { store.sheetDismissed(from: session) }) { sheet in
                Group {
                    switch sheet {
                    case .document, .newTab:
                        NewDocumentView(store: store, parent: session.url.deletingLastPathComponent(), owner: session)
                    case .rename:
                        NameSheet(title: "Rename Document", label: "Name", action: "Rename",
                                  initial: session.url.libraryTitle) { name in
                            store.relocate(session.url, parent: session.url.deletingLastPathComponent(),
                                           name: name, from: session)
                        }
                    case .export:
                        ExportSheet(store: store, url: session.url, owner: session)
                    }
                }
                .editorFailure(session, store: store, inSheet: true)
            }
            .editorFailure(session, store: store, inSheet: false)
    }
}

private extension View {
    func editorFailure(_ session: EditorSession, store: DocumentStore, inSheet: Bool) -> some View {
        alert(session.url.libraryTitle, isPresented: Binding(
            get: { session.failure != nil && (session.sheet != nil) == inSheet },
            set: { if !$0 { session.failure = nil } }
        )) {
            if session.buffer.dirty {
                Button("Save a Copy") { store.saveCopy(session) }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK") {}
            }
        } message: {
            Text(session.failure ?? "")
        }
    }
}
