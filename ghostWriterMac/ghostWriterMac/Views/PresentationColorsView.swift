import SwiftUI

struct PresentationColorsView: View {
	@Binding var style: PresentationStyle
	@Binding var role: PresentationColor
	let styleID: String
	@Binding var invalid: Bool
	@State private var input = ""
	private var hex: String { style[color: role] }

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Picker("Color Scheme", selection: Binding<PowerPointTheme?>(get: {
				style.customPalette ? nil : style.theme
			}, set: { theme in
				if let theme { style.setPalette(theme) }
				input = hex
			})) {
				ForEach(PowerPointTheme.allCases) { theme in Text(theme.label).tag(Optional(theme)) }
				if style.customPalette { Text("Custom").tag(nil as PowerPointTheme?) }
			}
			.pickerStyle(.menu)
			PresentationPicker("Apply to", selection: $role)
			ColorPicker("Color", selection: Binding(get: { Color(presentationHex: hex) }, set: { value in
				guard let rgb = NSColor(value).usingColorSpace(.sRGB) else { return }
				let components = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
				style[color: role] = components.map { String(format: "%02X", Int((max(0, min(1, $0)) * 255).rounded())) }.joined()
				input = hex
			}), supportsOpacity: false)
			LabeledContent("Hex Color") {
				TextField("Hex Color", text: $input)
					.labelsHidden()
					.ghostField()
					.onChange(of: input) { _, value in
						let valid = PresentationColor.normalized(value)
						invalid = valid == nil
						if let valid, valid != hex { style[color: role] = valid }
					}
			}
			if PresentationColor.normalized(input) == nil {
				Text("Enter six hexadecimal digits, such as 23433A.")
			}
		}
		.ghostControl()
		.onChange(of: hex, initial: true) { _, value in input = value }
		.onChange(of: role) { input = hex }
		.onChange(of: styleID) { input = hex }
		.onAppear { input = hex }
		.onDisappear { invalid = false }
	}
}
