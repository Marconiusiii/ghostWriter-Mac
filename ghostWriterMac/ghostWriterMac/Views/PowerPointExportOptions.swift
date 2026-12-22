import SwiftUI

struct PowerPointExportOptions: View {
	let store: PresentationStyleStore
	@Environment(\.openWindow) private var openWindow

	var body: some View {
		PresentationStylePicker(store: store)
		Button("PowerPoint Style Designer…") {
			openWindow(id: PowerPointStyleDesigner.windowID)
		}
		.ghostSecondary()
	}
}

struct PresentationStylePicker: View {
	let store: PresentationStyleStore

	var body: some View {
		Picker("Presentation Style", selection: Binding(get: { store.selectedID }, set: store.select)) {
			ForEach(store.entries) { entry in
				Text(verbatim: entry.name).tag(entry.id)
			}
		}
		.pickerStyle(.menu)
		.ghostControl()
	}
}
