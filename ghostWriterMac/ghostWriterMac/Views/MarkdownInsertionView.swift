import SwiftUI

struct MarkdownInsertionView: View {
    @State var label: String
    @State private var address = ""
    let insert: (MarkdownInsertionCommand) -> Void

    private var text: String { label.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var url: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Insert Link").ghostHeading()
            LabeledContent("Link Text") {
                TextField("Link Text", text: $label, prompt: Text("")).labelsHidden().ghostField()
            }
            LabeledContent("Address") {
                TextField("Address", text: $address, prompt: Text("")).labelsHidden().ghostField()
            }
            SheetButtons(action: "Insert", enabled: !text.isEmpty && !url.isEmpty &&
                         MarkdownRenderer.safeLinkDestination(url) != nil) {
                insert(.link(label: text, address: url))
            }
        }
        .ghostSheet("Insert Link")
    }
}
