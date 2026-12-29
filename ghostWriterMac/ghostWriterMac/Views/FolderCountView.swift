import SwiftUI

struct FolderCountView: View {
	let store: DocumentStore
	let folder: URL
	@Environment(\.dismiss) private var dismiss
	@State private var result: FolderStatistics?
	@State private var failure: String?
	@State private var status = "Preparing count…"
	@State private var completed = 0
	@State private var total = 0

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Total Word Count").ghostHeading()
			Text(verbatim: store.folderName(folder)).font(GhostType.documentTitle)
			if let result {
				if !result.failures.isEmpty { Text("Partial Total").ghostHeading() }
				LabeledContent("Words", value: result.text.words.formatted())
				LabeledContent("Sentences", value: result.text.sentences.formatted())
				LabeledContent("Characters", value: result.text.characters.formatted())
				LabeledContent("Documents Counted", value: "\(result.counted.formatted()) of \(result.attempted.formatted())")
				if !result.failures.isEmpty {
					Text("Files Not Counted").ghostHeading()
					List(result.failures, id: \.self) { message in
						Text(verbatim: message).fixedSize(horizontal: false, vertical: true).ghostRow()
					}
					.ghostList("Files Not Counted")
					.frame(maxHeight: GhostSize.compilationListHeight)
				}
			} else if let failure {
				Text(verbatim: failure).fixedSize(horizontal: false, vertical: true)
			} else {
				ProgressView(value: Double(completed), total: Double(max(1, total))) {
					Text(verbatim: status)
				} currentValueLabel: {
					Text("\(completed) of \(total) documents processed")
				}
			}
			HStack {
				Spacer()
				if result == nil && failure == nil {
					Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).ghostSecondary()
				} else {
					Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).ghostPrimary()
				}
			}
		}
		.ghostSheet("Total Word Count")
		.frame(width: GhostSize.compilationWidth)
		.task {
			do {
				result = try await store.countFolder(folder) { completed, total, status in
					self.completed = completed
					self.total = total
					self.status = status
				}
			} catch is CancellationError {
				return
			} catch {
				failure = error.localizedDescription
			}
		}
	}
}
