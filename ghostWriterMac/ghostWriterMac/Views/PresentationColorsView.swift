import SwiftUI

struct PresentationColorsView: View {
	@Bindable var session: PresentationStyleSession
	@Environment(AppSettings.self) private var settings
	private var role: PresentationColor { session.color }
	private var hex: String { session.draft[color: role] }
	@State private var input = ""

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Picker("Color Scheme", selection: Binding<PowerPointTheme?>(get: {
				session.draft.customPalette ? nil : session.draft.theme
			}, set: { theme in
				if let theme { session.draft.setPalette(theme) }
				input = hex
			})) {
				ForEach(PowerPointTheme.allCases) { theme in Text(theme.label).tag(Optional(theme)) }
				if session.draft.customPalette { Text("Custom").tag(nil as PowerPointTheme?) }
			}
			.pickerStyle(.menu)
			PresentationPicker("Apply to", selection: $session.color)
			Button {
				PresentationColorPanel.shared.show(session, settings: settings)
			} label: {
				Label {
					Text("Color…")
				} icon: {
					Image(systemName: "square.fill")
						.foregroundStyle(Color(presentationHex: session.pendingColor ?? hex))
				}
			}
			.ghostSecondary()
			LabeledContent("Hex Color") {
				TextField("Hex Color", text: $input)
					.labelsHidden()
					.ghostField()
					.onChange(of: input) { _, value in
						let valid = PresentationColor.normalized(value)
						session.invalidColor = valid == nil
						if let valid, valid != hex { session.draft[color: role] = valid }
					}
			}
			if PresentationColor.normalized(input) == nil {
				Text("Enter six hexadecimal digits, such as 23433A.")
			}
		}
		.ghostControl()
		.onChange(of: hex, initial: true) { _, value in input = value }
		.onChange(of: role) { input = hex }
		.onChange(of: session.invalidColor) { _, invalid in
			if !invalid, PresentationColor.normalized(input) == nil { input = hex }
		}
		.onAppear { input = hex }
		.onDisappear { session.invalidColor = false }
	}
}
