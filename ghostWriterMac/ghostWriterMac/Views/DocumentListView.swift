import SwiftUI

struct DocumentListView: View {
    @Bindable var store: DocumentStore
    let focused: FocusState<Bool>.Binding

    var body: some View {
        List(store.visible, id: \.self, selection: Binding<URL?>(get: { store.selected }, set: store.select)) { url in
            DocumentRow(store: store, url: url)
        }
        .focused(focused)
        .contextMenu(forSelectionType: URL.self) { urls in
            if let url = urls.first { DocumentContextMenu(store: store, url: url) }
        } primaryAction: { urls in
            if let url = urls.first { store.open(url) }
        }
        .onKeyPress(keys: [.downArrow], phases: .down) { press in
            guard press.modifiers.contains(.command),
                  press.modifiers.intersection([.option, .control, .shift]).isEmpty,
                  let url = store.selected else { return .ignored }
            store.open(url)
            return .handled
        }
        .listStyle(.inset)
        .ghostList("Documents")
        .searchable(text: $store.search, placement: .toolbar, prompt: "Search Documents")
    }
}

extension DocumentStore {
    func folderName(_ url: URL) -> String {
        url.path == root.path ? storage.name : DocumentStorageKey.key(for: url, relativeTo: root)
    }
}
