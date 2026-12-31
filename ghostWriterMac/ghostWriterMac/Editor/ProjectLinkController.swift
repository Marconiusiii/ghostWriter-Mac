import AppKit

@MainActor enum ProjectLinkController {
	static func request(_ reference: String, document: URL, store: ProjectFolderStore,
						window: NSWindow, image: Bool) async -> RenderSession.AccessChoice {
		guard window.attachedSheet == nil, window.isKeyWindow else { return .cancel }
		let alert = NSAlert()
		alert.messageText = String(localized: "File Access")
		let target = ProjectResourceResolver.Reference(reference)
		let absolute = target?.fileURL == true
		let filename = target?.filename ?? String(localized: "the referenced file")
		alert.informativeText = absolute
			? String(localized: "Choose the folder containing \(filename).")
			: String(localized: "Choose the folder containing this document and its referenced files.")
		let file = absolute ? URL(fileURLWithPath: target?.path ?? "", isDirectory: false) : document
		let suggested = ProjectFolderStore.suggestedParent(for: file)
		if let suggested {
			alert.addButton(withTitle: String(localized: "Allow Access to \(suggested.lastPathComponent)..."))
		}
		alert.addButton(withTitle: suggested == nil ? String(localized: "Choose Folder...") : String(localized: "Choose Another Folder..."))
		if image { alert.addButton(withTitle: String(localized: "Continue Without Local Files")) }
		alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
		let response = await alert.beginSheetModal(for: window)
		let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
		let choose = suggested == nil ? 0 : 1
		if image && index == choose + 1 { return .skip }
		guard index == 0 || index == choose else { return .cancel }
		let start = index == 0 ? suggested : nil
		return await store.pickFolder(containing: file, in: window, startingAt: start) ? .retry : .cancel
	}

	static func open(_ destination: String, session: EditorSession, manager: EditorWindowManager,
					window: NSWindow) async {
		guard let document = session.externalURL, let ref = ProjectResourceResolver.Reference(destination) else { return }
		let store = manager.settings.projectFolders
		for attempt in 0...1 {
			let project = ProjectResourceResolver.Project(document: document, folders: store.folders,
				websiteRoot: manager.settings.websiteRoots.root(for: document))
			do {
				let file = try await Task.detached(priority: .userInitiated) { try project.file(ref) }.value
				guard !session.closed, session.externalURL == document, window.isKeyWindow,
						manager.active === session, project.folders == store.folders,
						project.websiteRoot == manager.settings.websiteRoots.root(for: document) else { return }
				defer { withExtendedLifetime(file) {} }
				let url = file.url
				switch url.pathExtension.lowercased() {
				case "md", "markdown":
					manager.openFiles([url], fromProject: true)
				case "pdf", "txt", "rtf", "html", "htm", "csv", "doc", "docx", "ppt", "pptx", "xls", "xlsx",
						"pages", "numbers", "key", "epub", "png", "jpg", "jpeg", "svg", "gif", "webp", "heic",
						"tif", "tiff", "wav", "mp3", "m4a", "mov", "mp4":
					guard NSWorkspace.shared.open(url) else { throw ProjectResourceResolver.Failure.unavailable }
				default:
					throw ProjectResourceResolver.Failure.invalidReference
				}
				return
			} catch {
				guard !session.closed, session.externalURL == document, window.isKeyWindow else { return }
				if attempt == 0, error is ProjectFolder.Failure || (error as? ProjectResourceResolver.Failure) == .outsideProject {
					guard await request(destination, document: document, store: store, window: window, image: false) == .retry else { return }
					continue
				}
				let alert = NSAlert()
				alert.messageText = String(localized: "Could not open \(ref.filename).")
				alert.informativeText = String(localized: "Check the link and the file's location.")
				_ = await alert.beginSheetModal(for: window)
				return
			}
		}
	}

	// A linked document without a writable folder still needs an individual grant.
	static func authorizeSave(_ session: EditorSession) -> Bool {
		guard let file = session.externalDocument, file.fromProject, session.buffer.dirty else { return true }
		let panel = NSOpenPanel()
		panel.title = String(localized: "Choose \(file.url.lastPathComponent) to Save Changes")
		panel.prompt = String(localized: "Allow Saving")
		panel.directoryURL = file.url.deletingLastPathComponent()
		panel.allowedContentTypes = [ExternalMarkdownDocument.type]
		guard panel.runModal() == .OK, let selected = panel.url else { return false }
		guard let document = try? ExternalMarkdownDocument(selected), document.url == file.url else {
			session.failure = String(localized: "Choose \(file.url.lastPathComponent) in its original folder to save your edits.")
			return false
		}
		session.externalDocument = document
		return true
	}
}
