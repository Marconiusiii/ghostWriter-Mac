import SwiftUI

struct PowerPointExportOptions: View {
	@Binding var theme: PowerPointTheme

	var body: some View {
		Picker("Presentation Style", selection: $theme) {
			ForEach(PowerPointTheme.allCases) { style in
				Text(style.label).tag(style)
			}
		}
		.pickerStyle(.menu)
		.ghostControl()
	}
}
