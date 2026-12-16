import SwiftUI

struct NewDocumentView: View {
    let store: DocumentStore
    let parent: URL
    var owner: EditorSession? = nil
    var body: some View {
        NameSheet(title: "New Document", label: "Document Name", action: "Create") {
            store.create($0, parent: parent, folder: false, from: owner)
        }
    }
}

struct NameSheet: View {
    let title: String
    let label: String
    let action: String
    var initial = ""
    let submit: (String) -> Void
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text(title).ghostHeading()
            LabeledContent(label) {
                TextField(label, text: $name).labelsHidden().ghostField()
            }
            SheetButtons(action: action, enabled: name != initial &&
                         !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                submit(name)
            }
        }
        .ghostSheet(title)
        .onAppear { name = initial }
    }
}

struct SheetButtons: View {
    let action: String
    var enabled = true
    let submit: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: GhostSpace.row) {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).ghostSecondary()
            Button(action, action: submit).keyboardShortcut(.defaultAction)
                .ghostPrimary().disabled(!enabled)
        }
    }
}
