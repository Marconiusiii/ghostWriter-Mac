import SwiftUI

struct TableInsertionView: View {
	@State private var columns = 2
	@State private var rows = 3
	let actions: InsertionWindowController.Actions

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
			InsertionButtons(actions: actions) {
				actions.insert(.table(columns: columns, rows: rows))
			}
		}
	}
}
