import SwiftUI

struct PresentationAccessibilityStatusBar: View {
	let status: PresentationStyleEvaluator.Status
	@State private var reviewing = false

	var body: some View {
		HStack(spacing: GhostSpace.section) {
			Text(verbatim: status.message)
				.font(GhostType.detail)
				.accessibilityRepresentation { Text("Accessibility Status Bar, \(status.message)") }
				.fixedSize(horizontal: false, vertical: true)
			Spacer()
			if !status.issues.isEmpty {
				Button("Review Issues…") { reviewing = true }
					.ghostSecondary()
			}
		}
		.padding(GhostSpace.section)
		.frame(minHeight: GhostSize.presentationStatus)
		.background(GhostPalette.panel)
		.sheet(isPresented: $reviewing) { PresentationIssuesView(issues: status.issues) }
	}
}
