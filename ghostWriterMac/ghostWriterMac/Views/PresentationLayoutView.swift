import SwiftUI

struct PresentationPicker<Value: CaseIterable & RawRepresentable & Hashable>: View where Value.RawValue == String {
	let title: LocalizedStringKey
	@Binding var selection: Value

	init(_ title: LocalizedStringKey, selection: Binding<Value>) {
		self.title = title
		_selection = selection
	}

	var body: some View {
		Picker(title, selection: $selection) {
			ForEach(Array(Value.allCases), id: \.self) { value in
				Text(NSLocalizedString(value.rawValue, comment: "")).tag(value)
			}
		}
		.pickerStyle(.menu)
		.ghostControl()
	}
}

struct PresentationLayoutView: View {
	@Binding var layout: PresentationLayout

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			PresentationPicker("Slide Size", selection: $layout.size)
			PresentationPicker("Content Spacing", selection: $layout.spacing)
			PresentationPicker("Slide Margins", selection: $layout.margin)
			PresentationPicker("Image Alignment", selection: $layout.imageAlignment)
			PresentationPicker("Image Size", selection: $layout.imageSize)
		}
	}
}
