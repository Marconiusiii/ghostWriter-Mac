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
					store.locationTitle.ghostHeading()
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
		return List(selection: Binding<Set<URL>>(get: { store.selection }, set: store.setSelection)) {
			LibraryRows(store: store, items: files, order: order, voiceOverRow: $voiceOverRow)
		}
		.focused($focus, equals: .documents)
		.onChange(of: voiceOverRow) { _, row in
			if let row { drag.navigate(to: row, in: store, spokenByRow: true) }
		}
		.onChange(of: store.selected) { _, row in
			if voiceOver, let row { drag.navigate(to: row, in: store, spokenByRow: true) }
		}
		.focusedValue(\.libraryBrowser, store)
		.onCommand(#selector(NSText.copy(_:)), perform: store.selection.isEmpty ? nil : {
			store.clipboard.copy(store.orderedItems(store.selection), from: store)
		})
		.onCommand(#selector(NSText.paste(_:))) {
			store.clipboard.paste(into: store.directory, in: store, moving: false)
		}
		.onKeyPress(keys: [.return], phases: .down) { press in
			guard press.modifiers.isEmpty, let url = store.selected, store.sheet == nil else { return .ignored }
			store.sheet = .rename(url)
			return .handled
		}
		.contextMenu(forSelectionType: URL.self) { urls in
			if urls.isEmpty {
				PasteLibraryItems(store: store, folder: store.directory)
			} else if urls.count > 1 {
				LibrarySelectionActions(store: store, urls: store.orderedItems(urls))
			} else if let url = urls.first {
				if url.hasDirectoryPath {
					FolderContextMenu(store: store, url: url, includeExport: true)
					DocumentMovementActions(store: store, url: url, files: store.siblings(of: url))
				} else {
					DocumentContextMenu(store: store, url: url, files: store.siblings(of: url))
				}
			}
		} primaryAction: { urls in
			store.openItems(store.orderedItems(urls))
		}
		.onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
			guard store.sheet == nil else { return .ignored }
			let modifiers = press.modifiers.intersection([.command, .option, .control, .shift])
			if modifiers == .command, press.key == .upArrow {
				return press.phase == .down && store.openParent() ? .handled : .ignored
			}
			guard let url = store.selection.first else { return .ignored }
			if modifiers == [.command, .control], store.canReorder(url), store.documentDrag.source == nil {
				store.moveSelection(store.orderedItems(store.selection), step: press.key == .upArrow ? .up : .down)
				return .handled
			}
			guard press.phase == .down, modifiers == .command, press.key == .downArrow else { return .ignored }
			store.openItems(store.orderedItems(store.selection))
			return .handled
		}
		.listStyle(.inset)
		.ghostList("Documents")
	}

}

extension DocumentStore {
	var locationTitle: Text {
		switch location {
		case .all: Text("All Documents")
		case .folder(let url): Text(verbatim: url == root ? storage.name : url.libraryTitle)
		case .deleted: Text("Recently Deleted")
		}
	}

	func folderName(_ url: URL) -> String {
		url.path == root.path ? storage.name : DocumentStorageKey.key(for: url, relativeTo: root)
	}
}

private struct LibraryRows: View {
	let store: DocumentStore
	let items: [URL]
	let order: ManualOrder?
	let voiceOverRow: AccessibilityFocusState<URL?>.Binding

	var body: some View {
		ForEach(items, id: \.self) { url in
			if url.hasDirectoryPath && store.query.isEmpty && store.hasChildren(url) {
				DisclosureGroup(isExpanded: Binding(
					get: { store.listExpansion.contains(url) },
					set: { expanded in
						if expanded {
							store.listExpansion.insert(url)
						} else {
							store.listExpansion.remove(url)
							if store.selection.contains(where: { $0.pathComponents.starts(with: url.pathComponents) }) {
								store.setSelection(store.selection.union([url]))
							}
						}
					}
				)) {
					LibraryRows(store: store, items: store.children(in: url), order: order, voiceOverRow: voiceOverRow)
				} label: {
					row(url)
				}
				.tag(url)
			} else {
				row(url).tag(url)
			}
		}
	}

	private func row(_ url: URL) -> some View {
		DocumentRow(store: store, url: url, dragOrder: order)
			.accessibilityFocused(voiceOverRow, equals: url)
			.accessibilityActions {
				if store.selection.count > 1 && store.selection.contains(url) {
					LibrarySelectionActions(store: store, urls: store.orderedItems(store.selection))
				} else {
					DocumentMovementActions(store: store, url: url, files: items)
					Button("Move To...") { store.sheet = .move([url]) }
				}
			}
	}
}
