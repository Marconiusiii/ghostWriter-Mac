import SwiftUI

struct PresentationTypographyView: View {
	@Binding var role: PresentationText
	@Binding var type: PresentationType
	@State private var families = [String]()

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			PresentationPicker("Apply to", selection: $role)
			Picker("Font Family", selection: $type.family) {
				if !families.contains(type.family) {
					Text(verbatim: type.family).tag(type.family)
				}
				ForEach(families, id: \.self) { name in Text(verbatim: name).tag(name) }
			}
			.pickerStyle(.menu)
			.onAppear {
				families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }
					.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
			}
			Picker("Fallback Font", selection: Binding(get: {
				type.fallback ?? (role == .code ? .courier : .arial)
			}, set: { type.fallback = $0 })) {
				ForEach(PresentationFontFallback.allCases, id: \.self) { font in Text(font.rawValue).tag(font) }
			}
			.pickerStyle(.menu)
			Stepper("Font Size, \(type.size) pt", value: $type.size, in: 6...144)
			HStack(spacing: GhostSpace.section) {
				Toggle("Bold", isOn: $type.bold)
				Toggle("Italic", isOn: $type.italic)
			}
			.toggleStyle(.checkbox)
			PresentationPicker("Alignment", selection: $type.alignment)
			Stepper("Line Spacing, \(type.linePercent)%", value: $type.linePercent, in: 100...200, step: 5)
		}
		.ghostControl()
	}
}
