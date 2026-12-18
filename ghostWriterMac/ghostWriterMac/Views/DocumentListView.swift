import SwiftUI

private enum LibraryFocus: Hashable { case documents, search }

struct DocumentListView: View {
    @Bindable var store: DocumentStore
    @Binding var initializedFocus: Bool
    @AccessibilityFocusState(for: .voiceOver) private var voiceOverRow: URL?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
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
                        .accessibilityLabel("Search Documents")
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
        let drag = store.documentDrag
        let order = voiceOver ? drag.navigationOrder(in: store) : nil
        return List(files, id: \.self, selection: Binding<URL?>(get: { store.selected }, set: store.select)) { url in
            DocumentRow(store: store, url: url, dragOrder: order)
                .accessibilityFocused($voiceOverRow, equals: url)
                .accessibilityActions {
                    DocumentMovementActions(store: store, url: url, files: files)
                    Button("Move To...") { store.sheet = .move(url) }
                }
        }
        .focused($focus, equals: .documents)
        .onChange(of: voiceOverRow) { _, row in
            if let row { drag.navigate(to: row, in: store, spokenByRow: order != nil) }
        }
        .onChange(of: store.selected) { _, row in
            if voiceOver, let row { drag.navigate(to: row, in: store, spokenByRow: order != nil) }
        }
        .focusedValue(\.movingDocument, store.selected)
        .contextMenu(forSelectionType: URL.self) { urls in
            if let url = urls.first {
                DocumentContextMenu(store: store, url: url, files: files)
            }
        } primaryAction: { urls in
            if let url = urls.first { store.open(url) }
        }
        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
            guard let url = store.selected, store.sheet == nil else { return .ignored }
            let modifiers = press.modifiers.intersection([.command, .option, .control, .shift])
            if modifiers == [.command, .control], store.canReorder, store.documentDrag.source == nil {
                store.move(url, step: press.key == .upArrow ? .up : .down)
                return .handled
            }
            guard press.phase == .down, modifiers == .command, press.key == .downArrow else { return .ignored }
            store.open(url)
            return .handled
        }
        .listStyle(.inset)
        .ghostList("Documents")
    }

}

extension DocumentStore {
    func folderName(_ url: URL) -> String {
        url.path == root.path ? storage.name : DocumentStorageKey.key(for: url, relativeTo: root)
    }
}
