import SwiftUI

struct NewFolderView: View {
	let store: DocumentStore
	let parent: URL
	var body: some View {
		NameSheet(title: String(localized: "New Folder"), label: String(localized: "Folder Name"), action: String(localized: "Create")) {
			store.create($0, parent: parent, folder: true)
		}
	}
}
