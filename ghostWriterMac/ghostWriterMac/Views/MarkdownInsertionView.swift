import SwiftUI

struct MarkdownInsertionView: View {
    @State var label: String
    @State private var address = ""
    @State private var type = MarkdownLinkDestination.website
    let insert: (MarkdownInsertionCommand) -> Void

    private var text: String { label.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var destination: String? { type.destination(address) }

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Insert Link").ghostHeading()
            LabeledContent("Link Text") {
                TextField("Link Text", text: $label, prompt: Text("")).labelsHidden().ghostField()
            }
            Picker("Link Type", selection: $type) {
                ForEach(MarkdownLinkDestination.allCases, id: \.self) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .tint(GhostPalette.accent)
            LabeledContent(type.field) {
                TextField(type.field, text: $address, prompt: Text("")).labelsHidden().ghostField()
            }
            SheetButtons(action: "Insert", enabled: !text.isEmpty && destination != nil) {
                guard let destination, !text.isEmpty else { return }
                insert(.link(label: text, address: destination))
            }
        }
        .ghostSheet("Insert Link")
    }
}
