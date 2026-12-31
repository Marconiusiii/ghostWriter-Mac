import SwiftUI

struct FootnoteInsertionView: View {
	@State private var note = ""
	let actions: InsertionWindowController.Actions

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Insert Footnote").ghostHeading()
			LabeledContent("Footnote") {
				TextField("Footnote", text: $note, prompt: Text(""), axis: .vertical)
					.labelsHidden().lineLimit(3...8).ghostField()
			}
			InsertionButtons(actions: actions, enabled: !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
				actions.insert(.footnote(note))
			}
		}
	}
}
