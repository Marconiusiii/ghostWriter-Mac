import SwiftUI

struct PresentationTypographyView: View {
	@Binding var role: PresentationText
	@Binding var type: PresentationType
	@State private var families = [String]()

	private var spacingOptions: [Int] {
		let presets = [100, 115, 125, 150, 175, 200]
		return presets.contains(type.linePercent) ? presets : (presets + [type.linePercent]).sorted()
	}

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
			Stepper(value: $type.size, in: 6...144) {
				Text("Font Size")
				Text("\(type.size.formatted()) pt")
					.monospacedDigit()
			}
			.accessibilityValue(Text("\(type.size.formatted()) points"))
			HStack(spacing: GhostSpace.section) {
				Toggle("Bold", isOn: $type.bold)
				Toggle("Italic", isOn: $type.italic)
			}
			.toggleStyle(.checkbox)
			PresentationPicker("Alignment", selection: $type.alignment)
			Picker("Line Spacing", selection: $type.linePercent) {
				ForEach(spacingOptions, id: \.self) { value in
					switch value {
					case 100: Text("Single")
					case 200: Text("Double")
					default: Text("\(Double(value) / 100, format: .number) lines")
					}
				}
			}
			.pickerStyle(.menu)
		}
		.ghostControl()
	}
}
