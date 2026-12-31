import SwiftUI

struct SaveToLibraryView: View {
	let store: DocumentStore
	let session: EditorSession
	@Environment(AppSettings.self) private var settings
	@State private var includeImages = true
	@State private var saving = false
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
			Toggle("Include Local Images", isOn: $includeImages)
				.toggleStyle(.checkbox)
				.ghostControl()
			SheetButtons(action: String(localized: "Save"), enabled: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
				guard !saving, let window = NSApp.keyWindow else { return }
				saving = true
				Task {
					defer { saving = false }
					do { try await save(in: window) }
					catch { session.failure = error.localizedDescription }
				}
			}
		}
		.disabled(saving)
		.interactiveDismissDisabled(saving)
		.ghostSheet(String(localized: "Save to Library"))
	}

	private func save(in window: NSWindow) async throws {
		let text = session.buffer.currentText
		let source = session.externalURL
		let project = source.map { ProjectResourceResolver.Project(document: $0, folders: settings.projectFolders.folders,
			websiteRoot: settings.websiteRoots.root(for: $0)) }
		var images: DocumentAssets.Images = [:]
		if includeImages {
			let result = await Task.detached(priority: .userInitiated) {
				let sources = DocumentAssets.localSources(text)
				guard let project else { return DocumentAssets.Collection(missing: sources) }
				return DocumentAssets.collect(sources, project: project)
			}.value
			if !result.outside.isEmpty {
				let alert = NSAlert()
				alert.messageText = String(localized: "Include images outside the document folder or website?")
				alert.informativeText = result.outside.sorted().joined(separator: "\n")
				alert.addButton(withTitle: String(localized: "Include Images"))
				alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
				guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return }
			}
			images = result.images
			if !result.missing.isEmpty {
				guard let located = await MissingResourcesView.locate(result.missing, window: window, settings: settings,
					document: source, external: true) else { return }
				images.merge(located) { _, new in new }
			}
		}
		let plan = try await Task.detached(priority: .userInitiated) { [images] in
			try DocumentAssets.Plan(text, images: images)
		}.value
		guard session.externalURL == source, session.sheet == .saveToLibrary else { return }
		try store.saveToLibrary(session, name: name, parent: folder, assets: plan)
		session.sheet = nil
	}
}
