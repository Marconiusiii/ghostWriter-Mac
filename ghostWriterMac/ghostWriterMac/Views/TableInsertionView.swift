import SwiftUI

struct TableInsertionView: View {
    @State private var columns = 2
    @State private var rows = 3
    let insert: (MarkdownInsertionCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Insert Table").ghostHeading()
            Picker("Columns", selection: $columns) {
                ForEach(1...12, id: \.self) { Text(String($0)).tag($0) }
            }
            .tint(GhostPalette.accent)
            Picker("Rows", selection: $rows) {
                ForEach(2...20, id: \.self) { Text(String($0)).tag($0) }
            }
            .tint(GhostPalette.accent)
            SheetButtons(action: "Insert") {
                insert(.table(columns: columns, rows: rows))
            }
        }
        .ghostSheet("Insert Table")
    }
}
