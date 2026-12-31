import SwiftUI

struct PresentationIssuesView: View {
	let issues: [String]
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Review Issues").ghostHeading()
			List(issues.indices, id: \.self) { index in
				Text(verbatim: issues[index]).fixedSize(horizontal: false, vertical: true).ghostRow()
			}
			.ghostList("Issues")
			.frame(width: GhostSize.settings, height: GhostSize.list)
			HStack {
				Spacer()
				Button("Done") { dismiss() }.ghostPrimary().keyboardShortcut(.defaultAction)
			}
		}
		.ghostSheet(String(localized: "Review Issues"))
	}
}
