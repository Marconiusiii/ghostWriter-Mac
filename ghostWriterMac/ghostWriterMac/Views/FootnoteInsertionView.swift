import SwiftUI

struct FootnoteInsertionView: View {
    @State private var note = ""
    let insert: (MarkdownInsertionCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Insert Footnote").ghostHeading()
            LabeledContent("Footnote") {
                TextField("Footnote", text: $note, prompt: Text(""), axis: .vertical)
                    .labelsHidden().lineLimit(3...8).ghostField()
            }
            SheetButtons(action: "Insert", enabled: !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                insert(.footnote(note))
            }
        }
        .ghostSheet("Insert Footnote")
    }
}
