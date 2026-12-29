import SwiftUI

private enum LibraryFocus: Hashable { case documents, search, column(URL) }

struct DocumentListView: View {
	@Bindable var store: DocumentStore
	@Binding var initializedFocus: Bool
	@AccessibilityFocusState(for: .voiceOver) private var voiceOverRow: URL?
	@Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
	@FocusState private var focus: LibraryFocus?
	@State private var pendingListFocus: LibraryFocus?
	@Environment(\.controlActiveState) private var state
	@State private var announcement: Task<Void, Never>?

	@ViewBuilder private var contents: some View {
		let files = store.visible
		let count = store.count(showing: files.count)
		VStack(alignment: .leading, spacing: 0) {
			VStack(alignment: .leading, spacing: GhostSpace.row) {
				HStack {
					store.locationTitle.ghostHeading()
					Spacer()
					if store.location != .recents { sortMenu }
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
			if store.showsColumns {
				DocumentColumnView(store: store) { folder in
					let items = folder == store.directory ? files : store.children(in: folder)
					return documentList(items, column: folder)
				}
			} else {
				documentList(files)
			}
		}
		.background(GhostPalette.panel)
	}

	var body: some View {
		contents
		.task(id: state == .key && !store.working && !store.disconnected) {
			guard state == .key, !store.working, !store.disconnected, !initializedFocus else { return }
			await Task.yield()
			guard !Task.isCancelled, !initializedFocus else { return }
			initializedFocus = true
			if focus == nil { focus = store.showsColumns ? .column(store.directory) : .documents }
		}
		.focusedSceneValue(\.searchLibrary, store.sheet == nil && !store.working && !store.disconnected
							? { focus = .search } : nil)
		.onChange(of: voiceOverRow) { _, row in
			if let row { store.documentDrag.navigate(to: row, in: store, spokenByRow: true) }
		}
		.onChange(of: store.selected) { _, row in
			if voiceOver, let row { store.documentDrag.navigate(to: row, in: store, spokenByRow: true) }
		}
		.onChange(of: focus) { _, next in
			if case let .column(folder)? = next, folder != store.directory,
				store.displayedColumns.contains(folder) {
				store.selectColumn(folder, items: Array(store.columnSelection(in: folder)))
			}
		}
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

	private func documentList(_ files: [URL], column: URL? = nil) -> some View {
		let drag = store.documentDrag
		let order = voiceOver ? drag.navigationOrder(in: store) : nil
		let selection = Binding<Set<URL>>(
			get: { column.map { store.columnSelection(in: $0) } ?? store.selection },
			set: { items in
				if let column {
					guard store.displayedColumns.contains(column), !items.isEmpty || column == store.directory else { return }
					store.selectColumn(column, items: Array(items))
				} else if !store.showsColumns {
					store.setSelection(items)
				}
			}
		)
		let title: LocalizedStringKey = column.map { "\($0 == store.root ? store.storage.name : $0.libraryTitle)" } ?? "Documents"
		let target = column.map(LibraryFocus.column) ?? .documents
		let focusedRow = voiceOver ? voiceOverRow : nil
		let targets = store.openTargets(focusedRow: focusedRow)
		let openSelection: (() -> Void)? = targets.isEmpty ? nil : { open(targets, column: column) }
		func paste(moving: Bool) {
			store.clipboard.paste(in: store, moving: moving, focusedRow: voiceOver ? voiceOverRow : nil, column: column)
		}
		return List(selection: selection) {
			LibraryRows(store: store, items: files, order: order, voiceOverRow: $voiceOverRow)
		}
		.focused($focus, equals: target)
		.focusedValue(\.libraryPresentation, Binding(get: { store.presentation }, set: switchPresentation))
		.task(id: pendingListFocus) {
			guard pendingListFocus == target else { return }
			// Let SwiftUI finish removing the old list before requesting
			// keyboard focus, as on initial Library presentation.
			await Task.yield()
			guard !Task.isCancelled, pendingListFocus == target else { return }
			pendingListFocus = nil
			focus = target
		}
		.background {
			LibraryKeyEquivalents { event in
				guard focus == target, store.sheet == nil, !store.working, !store.disconnected else { return false }
				if store.handleLibraryUndo(event) { return true }
				let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
				let key = event.charactersIgnoringModifiers?.lowercased()
				if key == "o", flags == .command, let openSelection {
					if !event.isARepeat { openSelection() }
					return true
				}
				if key == "v", flags == .command || flags == [.command, .option] {
					guard store.clipboard.hasFiles else { return false }
					if !event.isARepeat { paste(moving: flags.contains(.option)) }
					return true
				}
				guard !store.selection.isEmpty else { return false }
				if flags == .command, event.specialKey == .delete {
					if !event.isARepeat { store.transfer(store.orderedItems(store.selection), operation: .trash) }
					return true
				}
				if flags == .command, key == "c" || key == "d" {
					guard !event.isARepeat else { return true }
					let items = store.orderedItems(store.selection)
					if key == "c" { store.clipboard.copy(items, from: store) }
					else { store.transfer(items, operation: .duplicate) }
					return true
				}
				guard flags.subtracting([.numericPad, .function]) == [.command, .control, .shift],
					store.documentDrag.source == nil, let arrow = event.specialKey,
					arrow == .upArrow || arrow == .downArrow else { return false }
				let items = store.orderedItems(store.selection)
				let step: DocumentStep = arrow == .upArrow ? .top : .bottom
				guard let first = items.first,
					store.currentOrder(for: first, selection: Set(items))?.placement(for: step) != nil else { return false }
				if !event.isARepeat { store.moveSelection(items, step: step) }
				return true
			}
		}
		.focusedValue(\.libraryBrowser, store)
		.focusedValue(\.libraryOpen, openSelection)
		.focusedValue(\.libraryExportFocus, focusedRow.map(LibraryExportFocus.row))
		.focusedValue(\.libraryMoveHere, { paste(moving: true) })
		.onCommand(#selector(NSText.copy(_:)), perform: store.selection.isEmpty ? nil : {
			store.clipboard.copy(store.orderedItems(store.selection), from: store)
		})
		.onCommand(#selector(NSText.paste(_:))) {
			paste(moving: false)
		}
		.onKeyPress(keys: [.return], phases: .down) { press in
			guard press.modifiers.isEmpty, let url = store.selected, store.sheet == nil else { return .ignored }
			store.sheet = .rename(url)
			return .handled
		}
		.contextMenu(forSelectionType: URL.self) { urls in
			LibraryContextActions(store: store, urls: urls)
		} primaryAction: { urls in
			open(urls, column: column)
		}
		.onKeyPress(keys: [.leftArrow, .rightArrow], phases: .down) { press in
			guard let column, column == store.directory, store.sheet == nil,
				press.modifiers.intersection([.command, .option, .control, .shift]).isEmpty else { return .ignored }
			let moved = press.key == .leftArrow ? store.openParent() : store.enterSelectedColumn()
			guard moved else { return .ignored }
			focus = .column(store.directory)
			return .handled
		}
		.onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
			guard store.sheet == nil else { return .ignored }
			let modifiers = press.modifiers.intersection([.command, .option, .control, .shift])
			if modifiers == .command, press.key == .upArrow {
				guard press.phase == .down, store.openParent() else { return .ignored }
				if column != nil { focus = .column(store.directory) }
				return .handled
			}
			if press.phase == .down, modifiers == .command, press.key == .downArrow, let openSelection {
				openSelection()
				return .handled
			}
			guard let url = store.selection.first else { return .ignored }
			if modifiers == [.command, .control], store.canReorder(url), store.documentDrag.source == nil {
				store.moveSelection(store.orderedItems(store.selection), step: press.key == .upArrow ? .up : .down)
				return .handled
			}
			return .ignored
		}
		.listStyle(.inset)
		.ghostList(title)
	}

	// Only the focused file list publishes this command. Search and the
	// sidebar change the presentation without transferring keyboard focus.
	private func switchPresentation(_ mode: LibraryPresentation) {
		guard store.presentation != mode else { return }
		store.setPresentation(mode)
		pendingListFocus = store.showsColumns ? .column(store.directory) : .documents
	}

	private func open(_ urls: Set<URL>, column: URL?) {
		store.openItems(store.orderedItems(urls))
		if column != nil, urls.count == 1, urls.first?.hasDirectoryPath == true {
			focus = .column(store.directory)
		}
	}

}

extension DocumentStore {
	var locationTitle: Text {
		switch location {
		case .recents: Text("Recents")
		case .all: Text("All Documents")
		case .folder(let url): Text(verbatim: url == root ? storage.name : url.libraryTitle)
		case .deleted: Text("Deleted")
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
			if store.disclosureState(for: url) != nil {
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

// SwiftUI's list key presses run after menu equivalents. Participate in
// AppKit's key-equivalent pass without adding a control or taking focus.
struct LibraryKeyEquivalents: NSViewRepresentable {
	let handle: (NSEvent) -> Bool

	final class KeyView: NSView {
		var handle: ((NSEvent) -> Bool)?

		override func performKeyEquivalent(with event: NSEvent) -> Bool {
			guard event.type == .keyDown, window?.isKeyWindow == true, window?.attachedSheet == nil,
				NSApp.modalWindow == nil, !(window?.firstResponder is NSTextView) else { return false }
			return handle?(event) == true
		}
	}

	func makeNSView(context: Context) -> KeyView { KeyView() }

	func updateNSView(_ view: KeyView, context: Context) {
		view.handle = handle
	}
}
