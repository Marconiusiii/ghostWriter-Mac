import SwiftUI

struct PowerPointExportOptions: View {
	let store: PresentationStyleStore
	let manageStyles: () -> Void

	var body: some View {
		PresentationStylePicker(store: store)
			.task { await store.refresh() }
		if let problem = store.problem { Text(problem).font(GhostType.detail) }
		ForEach(store.selected.style.fontSubstitutions, id: \.self) { message in
			Text(message).font(GhostType.detail)
		}
		Button("Manage Styles…", action: manageStyles)
			.ghostSecondary()
	}
}

struct PresentationStylePicker: View {
	let store: PresentationStyleStore

	var body: some View {
		Picker("Presentation Style", selection: Binding(get: { store.selectedID }, set: store.select)) {
			ForEach(store.entries) { entry in
				Text(verbatim: entry.displayName).tag(entry.id)
			}
		}
		.pickerStyle(.menu)
		.ghostControl()
	}
}
