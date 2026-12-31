import SwiftUI

struct RenameItemView: View {
	let store: DocumentStore
	let url: URL
	var body: some View {
		NameSheet(title: url.hasDirectoryPath ? String(localized: "Rename Folder") : String(localized: "Rename Document"),
					label: String(localized: "Name"), action: String(localized: "Rename"), initial: url.libraryTitle) {
			store.relocate(url, parent: url.deletingLastPathComponent(), name: $0)
		}
	}
}
