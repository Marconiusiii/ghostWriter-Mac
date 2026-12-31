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
			if !report.failures.isEmpty || !report.notices.isEmpty {
				List {
					if !report.failures.isEmpty {
						Text("Files That Could Not Be Imported").ghostHeading().ghostRow()
						rows(report.failures)
					}
					if !report.notices.isEmpty {
						Text("Imported with Changes").ghostHeading().ghostRow()
						rows(report.notices)
					}
				}
				.ghostList("Import Details")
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
		.ghostSheet(String(localized: "Import"))
	}

	private func rows(_ items: [DocumentImporter.Report.Problem]) -> some View {
		ForEach(items) { item in
			Text("\(item.name), \(item.reason)")
				.fixedSize(horizontal: false, vertical: true)
				.ghostRow()
		}
	}
}
