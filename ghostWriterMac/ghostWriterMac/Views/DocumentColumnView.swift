import SwiftUI

// The active folder and its ancestors stay in place while a selected
// subfolder previews its contents in the next list.
struct DocumentColumnView<Column: View>: View {
	let store: DocumentStore
	let column: (URL) -> Column

	var body: some View {
		let folders = store.displayedColumns
		GeometryReader { area in
			ScrollViewReader { reader in
				ScrollView(.horizontal) {
					HSplitView {
						ForEach(folders, id: \.self) { folder in
							column(folder)
								.frame(minWidth: GhostSize.sidebar)
						}
					}
					.accessibilityLabel("Document Columns")
					.frame(width: max(area.size.width, CGFloat(folders.count) * GhostSize.sidebar),
						   height: area.size.height)
					.id("columns")
				}
				.defaultScrollAnchor(.trailing)
				.onChange(of: folders) { _, _ in
					reader.scrollTo("columns", anchor: .trailing)
				}
			}
		}
		.background(GhostPalette.panel)
	}
}
