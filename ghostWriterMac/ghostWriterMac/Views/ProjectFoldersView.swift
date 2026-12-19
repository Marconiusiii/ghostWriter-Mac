import SwiftUI

struct ProjectFoldersView: View {
	let store: ProjectFolderStore
	@Environment(\.dismiss) private var dismiss
	@State private var selection: UUID?

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Project Folders").ghostHeading()
			List(store.folders, selection: $selection) { folder in
				let path = (folder.path as NSString).abbreviatingWithTildeInPath
				Text(verbatim: store.unavailable.contains(folder.id) ? "\(path), Unavailable" : path)
					.lineLimit(2)
					.truncationMode(.middle)
					.ghostRow()
			}
			.ghostList("Project Folders")
			.frame(width: GhostSize.settings, height: GhostSize.list)
			HStack(spacing: GhostSpace.row) {
				Button("Add Folder...") { store.chooseFolder() }
					.ghostSecondary()
				Button("Remove Folder") {
					if let selection { store.remove(selection) }
					selection = nil
				}
				.ghostSecondary()
				.disabled(!store.folders.contains { $0.id == selection })
				Spacer()
				Button("Done") { dismiss() }
					.keyboardShortcut(.defaultAction)
					.ghostPrimary()
			}
		}
		.ghostSheet("Project Folders")
		.task { await store.refresh() }
	}
}

extension ProjectFolderStore {
	func chooseFolder(containing document: URL? = nil) {
		guard let window = NSApp.keyWindow, window.attachedSheet == nil else { return }
		let panel = NSOpenPanel()
		panel.title = "Choose Project Folder"
		panel.prompt = "Choose"
		panel.canChooseDirectories = true
		panel.canChooseFiles = false
		panel.allowsMultipleSelection = false
		panel.canCreateDirectories = false
		if let document { panel.directoryURL = document.deletingLastPathComponent() }
		panel.beginSheetModal(for: window) { response in
			guard response == .OK, let folder = panel.url else { return }
			Task {
				// Release the panel's temporary grant once the read-only bookmark exists.
				defer { folder.stopAccessingSecurityScopedResource() }
				do {
					try await self.add(folder, containing: document)
				} catch {
					let alert = NSAlert()
					alert.messageText = error.localizedDescription
					_ = await alert.beginSheetModal(for: window)
				}
			}
		}
	}
}
