import SwiftUI

struct StylerCommands {
	let newStyle: () -> Void
	let selected: PresentationStyleFile?
	let perform: (PresentationStyleList.Action, PresentationStyleFile) -> Void
}

private struct StylerKey: FocusedValueKey {
	typealias Value = StylerCommands
}

extension FocusedValues {
	var styler: StylerCommands? {
		get { self[StylerKey.self] }
		set { self[StylerKey.self] = newValue }
	}
}

struct StylerLibraryView: View {
	let library: DocumentStore
	@Environment(AppSettings.self) private var settings
	@Environment(\.controlActiveState) private var state
	@State private var category: StylerSidebar.Category? = .powerPoint
	@State private var selection: String?
	@State private var cssSelection: DocumentStyle.Key?
	@State private var wordSelection: String?
	@State private var wordEntries: [WordStylesheetLoader.Choice] = []
	@State private var request: NewPresentationStyleView.Request?
	@State private var deleting: DeletePresentationStyleView.Request?
	@State private var error: String?

	private var store: PresentationStyleStore { library.presentationStyles }
	private var selected: PresentationStyleFile? { store.entries.first { $0.id == selection } }

	var body: some View {
		HSplitView {
			StylerSidebar(selection: $category)
			if category == .css {
				let entries = DocumentStyle.entries(settings.cssStylesheets)
				CSSStylesheetList(entries: entries, selection: $cssSelection)
				CSSStylesheetPreview(entry: entries.first { $0.id == cssSelection })
			} else if category == .word {
				WordStylesheetList(library: library, entries: $wordEntries, selection: $wordSelection)
				WordStylesheetPreview(selection: .init(
					root: library.root, filename: wordSelection, entries: wordEntries))
			} else {
				VStack(alignment: .leading, spacing: GhostSpace.section) {
					HStack {
						Text("PowerPoint").ghostHeading()
						Spacer()
						Button("New Style…", action: newStyle).ghostPrimary()
					}
					if let problem = store.problem { Text(problem) }
					PresentationStyleList(store: store, selection: $selection, perform: perform)
				}
				.padding(GhostSpace.margin)
				.frame(minWidth: GhostSize.settings, alignment: .topLeading)
				.foregroundStyle(GhostPalette.text)
				.ghostPage()
			}
		}
		.frame(minHeight: GhostSize.windowHeight)
		.navigationTitle("Styler")
		.focusedSceneValue(\.styler, category == .powerPoint && request == nil && deleting == nil && error == nil
			? StylerCommands(newStyle: newStyle, selected: selected, perform: perform) : nil)
		.onChange(of: state, initial: true) { _, value in
			guard value == .key, deleting == nil else { return }
			Task {
				if category == .css { await settings.stylesheetLibrary.refresh() }
				await store.refresh()
			}
		}
		.onChange(of: store.root, initial: true) { selection = store.selectedID }
		.sheet(item: $request) { action in
			NewPresentationStyleView(request: action, store: store) { entry in
				if action.mode == .create {
					PowerPointStyleDesigner.open(entry, store: store, settings: settings, isNew: true) {
						selection = entry.id
					}
				} else {
					selection = entry.id
					if action.mode == .duplicate { perform(.edit, entry) }
				}
			}
		}
		.sheet(item: $deleting) { target in
			DeletePresentationStyleView(request: target) {
				await delete(target)
			}
		}
		.alert("Could not update the style", isPresented: Binding(get: { error != nil },
			set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
	}

	private func newStyle() {
		request = .init(mode: .create, source: selected ?? store.selected, root: store.root)
	}

	private func delete(_ target: DeletePresentationStyleView.Request) async {
		defer { deleting = nil }
		let entry = target.entry
		do {
			guard target.root == store.root, !entry.builtIn, store.custom.contains(entry) else {
				throw PresentationStyleStorage.Failure.changed
			}
			if let editor = PresentationStyleWindowController.windows.editors[entry.id] {
				guard await editor.reviewAndClose() else { return }
				// Saving edits changes the version the user confirmed for deletion.
				guard editor.session.original == entry else { return }
			}
			guard target.root == store.root else { throw PresentationStyleStorage.Failure.unavailable }
			try await store.delete(entry)
			PresentationStylePreviewWindow.close(entry.id)
			selection = store.selectedID
		} catch { self.error = error.localizedDescription }
	}

	private func perform(_ action: PresentationStyleList.Action, _ entry: PresentationStyleFile) {
		selection = entry.id
		switch action {
		case .preview:
			PresentationStylePreviewWindow.show(entry, store: store, settings: settings)
		case .edit:
			PowerPointStyleDesigner.open(entry, store: store, settings: settings)
		case .duplicate:
			request = .init(mode: .duplicate, source: entry, root: store.root)
		case .delete:
			guard !entry.builtIn, let root = store.root, store.custom.contains(entry) else { return }
			deleting = .init(entry: entry, root: root, cloud: library.storage.cloud)
		case .rename:
			Task {
				if let editor = PresentationStyleWindowController.windows.editors[entry.id] {
					guard await editor.reviewAndClose() else { return }
				}
				guard let current = store.custom.first(where: { $0.id == entry.id }) else { return }
				PresentationStylePreviewWindow.close(entry.id)
				request = .init(mode: .rename, source: current, root: store.root)
			}
		}
	}
}

struct ThemeDescription: View {
	let text: String

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.row) {
			Text("Description").ghostHeading()
			Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(GhostSpace.row)
	}
}
