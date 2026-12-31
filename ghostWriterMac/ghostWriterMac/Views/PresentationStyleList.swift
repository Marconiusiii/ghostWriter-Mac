import SwiftUI

struct PresentationStyleList: View {
	typealias Entry = PresentationStyleFile
	enum Action {
		case edit, preview, duplicate, rename, delete
	}
	let store: PresentationStyleStore
	@Binding var selection: String?
	let perform: (Action, Entry) -> Void

	private func open(_ entry: Entry) {
		perform(entry.builtIn ? .preview : .edit, entry)
	}

	@ViewBuilder private func actions(_ entry: Entry) -> some View {
		if !entry.builtIn { Button("Edit") { perform(.edit, entry) } }
		Button("Preview") { perform(.preview, entry) }
		Button("Duplicate…") { perform(.duplicate, entry) }
		if !entry.builtIn {
			Button("Rename…") { perform(.rename, entry) }
			Button("Delete…", role: .destructive) { perform(.delete, entry) }
		}
	}

	private func row(_ entry: Entry) -> some View {
		Text(verbatim: entry.displayName)
			.ghostRow()
			.tag(entry.id)
			.accessibilityAction(.default) { open(entry) }
			.accessibilityActions { actions(entry) }
	}

	private var description: String? {
		if let theme = BuiltInExportTheme.find(selection) { return theme.slideDescription }
		guard let selection, let preset = PowerPointTheme(rawValue: selection) else { return nil }
		switch preset {
		case .warmPaper: return String(localized: "Dark green headings and warm black text on cream.")
		case .midnight: return String(localized: "Mint headings and cream text on dark brown.")
		case .highContrastLight: return String(localized: "Navy headings and black text on white.")
		case .highContrastDark: return String(localized: "Yellow headings and white text on black.")
		}
	}

	var body: some View {
		VStack(spacing: 0) {
			list
			Divider()
			let primaryActions = HStack(spacing: GhostSpace.row) {
				if let entry = store.entries.first(where: { $0.id == selection }) {
					Button("Preview") { perform(.preview, entry) }.ghostSecondary()
					Button("Duplicate…") { perform(.duplicate, entry) }.ghostSecondary()
				}
			}
			let customActions = HStack(spacing: GhostSpace.row) {
				if let entry = store.custom.first(where: { $0.id == selection }) {
					Button("Edit") { perform(.edit, entry) }.ghostSecondary()
					Button("Rename…") { perform(.rename, entry) }.ghostSecondary()
				}
			}
			HStack(spacing: GhostSpace.row) {
				ViewThatFits(in: .horizontal) {
					HStack(spacing: GhostSpace.row) {
						primaryActions
						customActions
					}
					VStack(alignment: .leading, spacing: GhostSpace.row) {
						primaryActions
						customActions
					}
				}
				Spacer()
				Text("\(store.entries.count) styles").font(GhostType.detail)
			}
			.padding(GhostSpace.row)
			if let description {
				Divider()
				ThemeDescription(text: description)
			}
		}
		.background(GhostPalette.panel)
	}

	private var list: some View {
		List(selection: $selection) {
			Section {
				ForEach(PresentationStyleStore.builtIns) { entry in row(entry) }
			} header: { Text("Built-in Styles").ghostHeading() }
			if !store.custom.isEmpty {
				Section {
					ForEach(store.custom) { entry in row(entry) }
				} header: { Text("Custom Styles").ghostHeading() }
			}
		}
		.ghostList("PowerPoint Styles")
		.contextMenu(forSelectionType: String.self) { ids in
			if let entry = store.entries.first(where: { ids.contains($0.id) }) { actions(entry) }
		} primaryAction: { ids in
			if let entry = store.entries.first(where: { ids.contains($0.id) }) { open(entry) }
		}
		.onKeyPress(.space, phases: .down) { press in
			guard press.modifiers.isEmpty,
				let entry = store.entries.first(where: { $0.id == selection }) else { return .ignored }
			perform(.preview, entry)
			return .handled
		}
		.onKeyPress(.return) {
			guard let entry = store.entries.first(where: { $0.id == selection }) else { return .ignored }
			open(entry)
			return .handled
		}
	}
}
