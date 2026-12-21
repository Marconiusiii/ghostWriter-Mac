import SwiftUI

struct PDFExportOptions: View {
	@Binding var includesTableOfContents: Bool
	@Binding var usesSmartPunctuation: Bool

	var body: some View {
		Toggle("Include Table of Contents", isOn: $includesTableOfContents)
			.toggleStyle(.checkbox)
			.ghostControl()
		Toggle("Use Smart Punctuation", isOn: $usesSmartPunctuation)
			.toggleStyle(.checkbox)
			.ghostControl()
	}
}
