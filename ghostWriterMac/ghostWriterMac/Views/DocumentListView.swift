import SwiftUI

private enum LibraryFocus: Hashable { case documents, search }

struct DocumentListView: View {
    @Bindable var store: DocumentStore
    @Binding var initializedFocus: Bool
    @FocusState private var focus: LibraryFocus?
    @Environment(\.controlActiveState) private var state
    @State private var announcement: Task<Void, Never>?

    var body: some View {
        let files = store.visible
        let count = store.count(showing: files.count)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: GhostSpace.row) {
                HStack {
                    Text("Documents").ghostHeading()
                    Spacer()
                    sortMenu
                }
                HStack {
                    TextField("Search Documents", text: $store.search)
                        .ghostField()
                        .focused($focus, equals: .search)
                        .autocorrectionDisabled()
                    if !store.search.isEmpty {
                        Button("Clear Search") {
                            store.search = ""
                            focus = .search
                        }
                        .ghostSecondary()
                    }
                }
                Text(verbatim: count.summary)
                    .font(GhostType.detail)
                    .foregroundStyle(GhostPalette.secondary)
            }
            .padding(GhostSpace.row)
            .foregroundStyle(GhostPalette.text)
            documentList(files)
        }
        .background(GhostPalette.panel)
        .task(id: state == .key && !store.working && !store.disconnected) {
            guard state == .key, !store.working, !store.disconnected, !initializedFocus else { return }
            await Task.yield()
            guard !Task.isCancelled, !initializedFocus else { return }
            initializedFocus = true
            if focus == nil { focus = .documents }
        }
        .focusedSceneValue(\.searchLibrary, store.sheet == nil && !store.working && !store.disconnected
                           ? { focus = .search } : nil)
        .onChange(of: store.search) { _, _ in
            announcement?.cancel()
            guard state == .key, focus == .search else { return }
            announcement = Task {
                if !store.query.isEmpty { try? await Task.sleep(for: .milliseconds(900)) }
                guard !Task.isCancelled else { return }
                await store.waitForSearch()
                guard !Task.isCancelled, state == .key, focus == .search else { return }
                let result = store.count(showing: store.visible.count)
                AccessibilityNotification.Announcement(result.announcement).post()
            }
        }
        .onChange(of: state) { _, value in
            if value != .key { announcement?.cancel() }
        }
        .onDisappear { announcement?.cancel() }
    }

    private var sortMenu: some View {
        Menu {
            Section("Sort By") {
                Picker("Sort By", selection: $store.sort.field) {
                    ForEach(DocumentSortField.allCases) { field in
                        Text(field.label).tag(field)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            if store.sort.field != .manual {
                Section("Sort Order") {
                    Picker("Sort Order", selection: $store.sort.direction) {
                        ForEach(SortDirection.allCases) { direction in
                            Text(direction.label(for: store.sort.field)).tag(direction)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
        .fixedSize()
        .ghostControl()
        .accessibilityValue(Text(store.sort.spokenDescription))
    }

    private func documentList(_ files: [URL]) -> some View {
        List(files, id: \.self, selection: Binding<URL?>(get: { store.selected }, set: store.select)) { url in
            DocumentRow(store: store, url: url)
                .accessibilityActions { reorderActions(url, in: files) }
        }
        .focused($focus, equals: .documents)
        .contextMenu(forSelectionType: URL.self) { urls in
            if let url = urls.first {
                DocumentContextMenu(store: store, url: url)
                reorderActions(url, in: files)
            }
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
    }

    @ViewBuilder
    private func reorderActions(_ url: URL, in files: [URL]) -> some View {
        if store.sort.field == .manual, store.query.isEmpty, let index = files.firstIndex(of: url) {
            let pinned = store.metadata.details(for: url).pinned
            if index > 0, store.metadata.details(for: files[index - 1]).pinned == pinned {
                Button("Move Up") { store.moveManually(url, by: -1) }
            }
            if index + 1 < files.count, store.metadata.details(for: files[index + 1]).pinned == pinned {
                Button("Move Down") { store.moveManually(url, by: 1) }
            }
        }
    }
}

extension DocumentStore {
    func folderName(_ url: URL) -> String {
        url.path == root.path ? storage.name : DocumentStorageKey.key(for: url, relativeTo: root)
    }
}
