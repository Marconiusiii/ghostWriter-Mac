import SwiftUI

struct DisconnectCloudView: View {
	let store: DocumentStore
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Disable iCloud Drive?").ghostHeading()
			Text("ghostWriter will save and close open iCloud documents. The files will stay in iCloud Drive.")
				.fixedSize(horizontal: false, vertical: true)
			SheetButtons(action: String(localized: "Save and Close")) {
				dismiss()
				Task { await store.disableCloud() }
			}
		}
		.ghostSheet(String(localized: "Disable iCloud Drive"))
	}
}
