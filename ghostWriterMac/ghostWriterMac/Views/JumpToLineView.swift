import SwiftUI

struct JumpToLineView: View {
    let status: EditorStatusController
    let jump: (Int) -> Void
    @State private var input = ""
    @State private var lines: LineNavigation?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Jump to Line").ghostHeading()
            LabeledContent("Line Number") {
                TextField("Line Number", text: $input, prompt: Text("")).labelsHidden().ghostField()
            }
            if let lines {
                Text("Enter a line number from 1 through \(lines.count).")
                    .font(GhostType.detail)
                    .foregroundStyle(GhostPalette.secondary)
            }
            SheetButtons(action: "Jump", enabled: lines != nil) {
                guard let lines else { return }
                do {
                    jump(try lines.destination(for: input))
                } catch {
                    failure = error.localizedDescription
                }
            }
        }
        .ghostSheet("Jump to Line")
        .task {
            do {
                lines = try await status.documentLines()
            } catch {
                guard !Task.isCancelled else { return }
                failure = "Could not count lines. Close Jump to Line and try again."
            }
        }
        .alert(failure ?? "", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) { Button("OK") {} }
    }
}
