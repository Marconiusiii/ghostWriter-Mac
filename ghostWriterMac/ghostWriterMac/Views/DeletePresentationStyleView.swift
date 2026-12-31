import SwiftUI

struct DeletePresentationStyleView: View {
	struct Request: Identifiable {
		let id = UUID()
		let entry: PresentationStyleFile
		let root: URL
		let cloud: Bool
	}

	let request: Request
	let confirm: () async -> Void
	@Environment(\.dismiss) private var dismiss
	@State private var deleting = false

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Delete Style").ghostHeading()
			Text("Are you sure you want to delete “\(request.entry.name)”?")
			if request.cloud {
				Text("This will permanently delete the style from iCloud and all devices using this Library.")
			} else {
				Text("This will permanently delete the style from your Library.")
			}
			HStack(spacing: GhostSpace.row) {
				Spacer()
				Button("Cancel", role: .cancel) { dismiss() }
					.ghostPrimary()
					.keyboardShortcut(.defaultAction)
				Button("Delete Style", role: .destructive) {
					guard !deleting else { return }
					deleting = true
					Task { await confirm() }
				}
				.buttonStyle(.bordered)
			}
		}
		.frame(width: GhostSize.settings, alignment: .leading)
		.fixedSize(horizontal: false, vertical: true)
		.disabled(deleting)
		.interactiveDismissDisabled(deleting)
		.onExitCommand { if !deleting { dismiss() } }
		.ghostSheet(String(localized: "Delete Style"))
	}
}
