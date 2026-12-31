import SwiftUI

struct ProjectFoldersView: View {
	let store: ProjectFolderStore
	@Environment(\.dismiss) private var dismiss
	@State private var selection: UUID?

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("File Access").ghostHeading()
			List(store.folders, selection: $selection) { folder in
				let path = (folder.path as NSString).abbreviatingWithTildeInPath
				let access = folder.allowsWriting ? String(localized: "Read and Write") : String(localized: "Read Only")
				let status = store.unavailable.contains(folder.id) ? String(localized: "Unavailable") : access
				Text(verbatim: "\(path), \(status)")
					.lineLimit(2)
					.truncationMode(.middle)
					.ghostRow()
			}
			.ghostList("File Access")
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
		.ghostSheet(String(localized: "File Access"))
		.task { await store.refresh() }
	}
}

extension ProjectFolderStore {
	// The save panel grants the HTML file alone. Keep this extra grant only for this export.
	func chooseExportDestination(for target: URL, in window: NSWindow) async throws -> URL? {
		let directory = target.deletingLastPathComponent()
		let panel = folderPanel(title: String(localized: "Choose \(directory.lastPathComponent) to Save Accompanying Files"),
								prompt: String(localized: "Allow Access"), directory: directory)
		guard await panel.beginSheetModal(for: window) == .OK, let folder = panel.url else { return nil }
		guard folder.resolvingSymlinksInPath().standardizedFileURL.path == directory.resolvingSymlinksInPath().standardizedFileURL.path else {
			folder.stopAccessingSecurityScopedResource()
			throw DocumentExporter.Failure.destinationFolder(directory.lastPathComponent)
		}
		return folder
	}

	func chooseFolder(containing document: URL? = nil) {
		guard let window = NSApp.keyWindow, window.attachedSheet == nil else { return }
		Task { _ = await pickFolder(containing: document, in: window) }
	}

	func pickFolder(containing document: URL?, in window: NSWindow, startingAt folderURL: URL? = nil) async -> Bool {
		let panel = folderPanel(title: String(localized: "File Access"), prompt: String(localized: "Allow Read and Write Access"),
								directory: folderURL ?? document?.deletingLastPathComponent())
		guard await panel.beginSheetModal(for: window) == .OK, let folder = panel.url else { return false }
		defer { folder.stopAccessingSecurityScopedResource() }
		do {
			try await add(folder, containing: document)
			return true
		} catch {
			let alert = NSAlert()
			alert.messageText = error.localizedDescription
			_ = await alert.beginSheetModal(for: window)
			return false
		}
	}
}

extension WebsiteRootStore {
	func chooseRoot(for document: URL) {
		guard let window = NSApp.keyWindow, window.attachedSheet == nil else { return }
		let panel = folderPanel(title: String(localized: "Set Website Root"), prompt: String(localized: "Set Website Root"),
								directory: root(for: document) ?? document.deletingLastPathComponent())
		panel.beginSheetModal(for: window) { response in
			guard response == .OK, let folder = panel.url else { return }
			defer { folder.stopAccessingSecurityScopedResource() }
			do {
				try self.set(folder, for: document)
			} catch {
				let alert = NSAlert()
				alert.messageText = String(localized: "Could not set the website root.")
				alert.informativeText = String(localized: "Choose the folder containing this document or one of its parent folders.")
				alert.beginSheetModal(for: window)
			}
		}
	}
}

private func folderPanel(title: String, prompt: String, directory: URL?) -> NSOpenPanel {
	let panel = NSOpenPanel()
	panel.title = title
	panel.prompt = prompt
	panel.canChooseDirectories = true
	panel.canChooseFiles = false
	panel.allowsMultipleSelection = false
	panel.canCreateDirectories = false
	panel.directoryURL = directory
	return panel
}
