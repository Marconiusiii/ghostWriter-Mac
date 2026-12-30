import SwiftUI

// The active folder and its ancestors stay in place while a selected
// subfolder previews its contents in the next list.
struct DocumentColumnView<Column: View>: View {
	let store: DocumentStore
	let column: (URL) -> Column

	var body: some View {
		let folders = store.displayedColumns
		let minimumWidth = CGFloat(folders.count) * GhostSize.sidebar
		GeometryReader { area in
			let columns = HSplitView {
				ForEach(folders, id: \.self) { folder in
					column(folder)
						.frame(minWidth: GhostSize.sidebar)
				}
			}
			.accessibilityLabel("Document Columns")
			.frame(width: max(area.size.width, minimumWidth), height: area.size.height)

			if minimumWidth <= area.size.width {
				columns
			} else {
				ScrollViewReader { reader in
					ScrollView(.horizontal) {
						columns.id("columns")
					}
					.defaultScrollAnchor(.trailing)
					.onChange(of: folders) { _, _ in
						reader.scrollTo("columns", anchor: .trailing)
					}
				}
			}
		}
		.background(GhostPalette.panel)
	}
}
