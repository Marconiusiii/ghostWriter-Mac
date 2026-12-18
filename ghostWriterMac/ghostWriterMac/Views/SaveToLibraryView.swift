import SwiftUI

struct SaveToLibraryView: View {
	let store: DocumentStore
	let session: EditorSession
	@State private var name: String
	@State private var folder: URL

	init(store: DocumentStore, session: EditorSession) {
		self.store = store
		self.session = session
		_name = State(initialValue: session.title)
		_folder = State(initialValue: store.directory)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Save to Library").ghostHeading()
			LabeledContent("Document Name") {
				TextField("Document Name", text: $name).labelsHidden().ghostField()
			}
			Picker("Library Folder", selection: $folder) {
				ForEach(store.directories, id: \.self) { directory in
					Text(verbatim: store.folderName(directory)).tag(directory)
				}
			}
			.pickerStyle(.menu)
			.ghostControl()
			SheetButtons(action: "Save", enabled: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
				do {
					try store.saveToLibrary(session, name: name, parent: folder)
					session.sheet = nil
				} catch {
					session.failure = error is LibraryError ? error.localizedDescription :
						"Could not save to the Library. Check available space or choose another folder."
				}
			}
		}
		.ghostSheet("Save to Library")
	}
}
