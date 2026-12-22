import SwiftUI

struct StylerLibraryView: View {
	static let windowID = "styler"
	let library: DocumentStore
	@Environment(AppSettings.self) private var settings
	@Environment(\.controlActiveState) private var state
	@State private var category: StylerSidebar.Category? = .powerPoint
	@State private var selection: String?
	@State private var request: NewPresentationStyleView.Request?
	@State private var deleting: PresentationStyleFile?
	@State private var error: String?

	private var store: PresentationStyleStore { library.presentationStyles }
	private var selected: PresentationStyleFile? { store.entries.first { $0.id == selection } }

	var body: some View {
		HSplitView {
			StylerSidebar(selection: $category)
			VStack(alignment: .leading, spacing: GhostSpace.section) {
				HStack {
					Text("PowerPoint").ghostHeading()
					Spacer()
					Text("\(store.entries.count) styles").font(GhostType.detail)
				}
				if let problem = store.problem { Text(problem) }
				PresentationStyleList(store: store, selection: $selection, perform: perform)
			}
			.padding(GhostSpace.margin)
			.frame(minWidth: GhostSize.settings, alignment: .topLeading)
			.foregroundStyle(GhostPalette.text)
			.ghostPage()
		}
		.frame(minHeight: GhostSize.windowHeight)
		.navigationTitle("Styler")
		.toolbar {
			ToolbarItemGroup {
				Button("New Style…") {
					request = .init(mode: .create, source: selected ?? store.selected, root: store.root)
				}
				.ghostPrimary()
				if let selected {
					if !selected.builtIn {
						Button("Edit") { perform(.edit, selected) }.ghostSecondary()
					}
					Button("Preview") { perform(.preview, selected) }.ghostSecondary()
					Button("Duplicate…") { perform(.duplicate, selected) }.ghostSecondary()
				}
			}
		}
		.ghostToolbar()
		.onChange(of: state, initial: true) { _, value in
			guard value == .key else { return }
			NSApp.keyWindow?.labelNativeToolbar("Styler")
			Task { await store.refresh() }
		}
		.onChange(of: store.root, initial: true) { selection = store.selectedID }
		.sheet(item: $request) { action in
			NewPresentationStyleView(request: action, store: store) { entry in
				selection = entry.id
				if action.mode != .rename { perform(.edit, entry) }
			}
		}
		.alert("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil },
			set: { if !$0 { deleting = nil } }), presenting: deleting) { entry in
			Button("Delete", role: .destructive) {
				Task {
					do {
						try await store.delete(entry)
						selection = store.selectedID
					} catch { self.error = error.localizedDescription }
				}
			}
			Button("Cancel", role: .cancel) {}
		}
		.alert("Could not update the style", isPresented: Binding(get: { error != nil },
			set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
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
		case .rename, .delete:
			Task {
				if let editor = PresentationStyleWindowController.windows.editors[entry.id] {
					guard await editor.reviewAndClose() else { return }
				}
				guard let current = store.custom.first(where: { $0.id == entry.id }) else { return }
				PresentationStylePreviewWindow.close(entry.id)
				if action == .rename {
					request = .init(mode: .rename, source: current, root: store.root)
				} else { deleting = current }
			}
		}
	}
}
