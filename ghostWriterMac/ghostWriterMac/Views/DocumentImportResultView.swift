import SwiftUI

struct DocumentImportResultView: View {
	let report: DocumentImporter.Report
	let total: Int
	let destination: String
	let done: () -> Void

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text(report.cancelled ? "Import Canceled" : report.imported.isEmpty ? "Import Failed" : "Import Complete")
				.ghostHeading()
			Text("\(report.imported.count) of \(total) imported into \(destination).")
				.fixedSize(horizontal: false, vertical: true)
			if !report.failures.isEmpty {
				List(report.failures) { issue in
					Text("\(issue.name), \(issue.reason)")
						.fixedSize(horizontal: false, vertical: true)
						.ghostRow()
				}
				.ghostList("Files That Could Not Be Imported")
				.frame(height: GhostSize.list)
			}
			HStack {
				Spacer()
				Button("Done", action: done)
					.keyboardShortcut(.defaultAction)
					.ghostPrimary()
			}
		}
		.frame(width: GhostSize.settings)
		.ghostSheet("Import")
	}
}
