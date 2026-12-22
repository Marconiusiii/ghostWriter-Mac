import SwiftUI

struct EPUBExportOptions: View {
	@Binding var style: DocumentStyle
	@Binding var usesSmartPunctuation: Bool
	let reportError: (String) -> Void

	var body: some View {
		DocumentStylePicker(title: "Stylesheet", style: Binding(
			get: { style },
			set: { if let selection = $0 { style = selection } }
		), reportError: reportError)
		.pickerStyle(.menu)
		.ghostControl()

		Toggle("Use Smart Punctuation", isOn: $usesSmartPunctuation)
			.toggleStyle(.checkbox)
			.ghostControl()
	}
}
