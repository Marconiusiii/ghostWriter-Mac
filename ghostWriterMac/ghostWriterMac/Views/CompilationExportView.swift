import SwiftUI

struct CompilationExportView: View {
	let store: DocumentStore
	@Environment(\.dismiss) private var dismiss
	@Environment(AppSettings.self) private var settings
	@State private var options = CompilationExportSettings()
	@State private var copyError: String?
	@State private var showingOptions = false
	@State private var exportTask: Task<Void, Never>?
	@State private var selection: CompilationSelection
	@State private var name: String
	@State private var expanded = Set<URL>()
	@State private var editing = false
	@State private var selected: URL?

	init(store: DocumentStore, selection: CompilationSelection) {
		self.store = store
		_selection = State(initialValue: selection)
		_name = State(initialValue: store.folderTitle(selection.directory))
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			if showingOptions {
				CompilationExportOptions(store: store, options: $options.current)
					.disabled(exportTask != nil)
			} else {
				Text(String(localized: "Export Compilation")).ghostHeading()
				LabeledContent("Document Name") {
					TextField("Document Name", text: $name, prompt: Text(""))
						.labelsHidden().ghostField()
				}
				Picker("Format", selection: $options.format) {
					ForEach(DocumentExportFormat.allCases, id: \.self) { format in
						Text(format.label).tag(format)
					}
				}
				.pickerStyle(.menu)
				.ghostControl()

				VStack(alignment: .leading, spacing: GhostSpace.small) {
					HStack(spacing: GhostSpace.row) {
						Text("Files and Folders").ghostHeading()
						let count = selection.includedDocuments.count
						Text(count == 1 ? "1 document included" : "\(count) documents included")
						Spacer()
						if selection.hasReorderableContents {
							Button(editing ? "Done Editing" : "Edit Order") {
								selected = nil
								editing.toggle()
							}
							.ghostSecondary()
						}
					}
					List(selection: $selected) {
						CompilationRows(selection: $selection, expanded: $expanded, editing: editing, announce: announce)
					}
					.listStyle(.inset)
					.ghostList("Files and Folders")
					.frame(height: GhostSize.compilationListHeight)
					.onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
						guard editing, let selected else { return .ignored }
						let modifiers = press.modifiers.intersection([.command, .control, .shift, .option])
						let up = press.key == .upArrow
						let step: DocumentStep
						switch modifiers {
						case [.command, .control]: step = up ? .up : .down
						case [.command, .control, .shift]: step = up ? .top : .bottom
						default: return .ignored
						}
						move(selected, step: step)
						return .handled
					}
					if editing {
						HStack(spacing: GhostSpace.small) {
							ForEach([DocumentStep.top, .up, .down, .bottom], id: \.self) { step in
								Button(NSLocalizedString(step.rawValue, comment: "")) {
									if let selected { move(selected, step: step) }
								}
								.ghostSecondary()
								.disabled(selected.flatMap { selection.placement(for: $0, step: step) } == nil)
							}
						}
					}
				}
			}

			HStack(spacing: GhostSpace.row) {
				if showingOptions && exportTask == nil {
					Button("Back") { showingOptions = false }.ghostSecondary()
				}
				Spacer()
				if exportTask != nil { ProgressView(options.current.exporter.copyingHTML ? "Copying…" : "Exporting…") }
				Button("Cancel") {
					if let exportTask { exportTask.cancel() }
					else { dismiss() }
				}
				.keyboardShortcut(editing ? nil : .cancelAction)
				.ghostSecondary()
				if showingOptions && exportTask == nil {
					Button(options.current.exporter.copyingHTML ? "Copy HTML" : "Export…", action: export)
						.ghostPrimary()
						.keyboardShortcut(.defaultAction)
						.disabled(!options.current.canExport)
				} else if !showingOptions && !editing {
					Button("Continue", action: continueToOptions)
						.ghostPrimary()
						.keyboardShortcut(.defaultAction)
						.disabled(title.isEmpty || selection.includedDocuments.isEmpty)
				}
			}
		}
		.interactiveDismissDisabled(exportTask != nil)
		.ghostSheet(showingOptions ? String(localized: "Export Options") : String(localized: "Export Compilation"))
		.frame(width: GhostSize.compilationWidth)
		.alert(copyError ?? "", isPresented: Binding(get: { copyError != nil }, set: { if !$0 { copyError = nil } })) {
			Button("OK") { copyError = nil }
		}
		.onExitCommand(perform: finishEditingWithEscape)
	}

	private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

	private func continueToOptions() {
		guard !editing, !title.isEmpty, let first = selection.includedDocuments.first else { return }
		let language = store.session(for: first)?.details.language ?? store.metadata.details(for: first).language
		options.prepare(settings: settings, language: DocumentLanguage.resolvedTag(language))
		showingOptions = true
	}

	private func export() {
		guard showingOptions, options.current.canExport, exportTask == nil,
			let window = NSApp.keyWindow else { return }
		let title = title
		let selection = selection
		let root = store.root
		let request = options.request(settings: settings, presentation: store.presentationStyles.selected.style)
		let format = request.options.format
		if request.options.copyingHTML {
			let parent = window.sheetParent ?? window
			exportTask = Task {
				defer { exportTask = nil }
				do {
					guard store.root == root else { throw LibraryError.changed }
					let sources = try await store.compilationSources(for: selection)
					let data = try await request.clipboardHTML(title: title, sources: sources)
					guard store.root == root, !store.disconnected else { throw LibraryError.changed }
					try HTMLClipboard.copy(data)
					dismiss()
					EditorAnnouncements.status(String(localized: "HTML copied to clipboard."), in: parent)
				} catch is CancellationError {
					return
				} catch {
					if !Task.isCancelled { copyError = error.localizedDescription }
				}
			}
			return
		}
		let panel = NSSavePanel()
		panel.allowedContentTypes = [format.contentType]
		panel.nameFieldStringValue = format.filename(for: title.replacingOccurrences(of: "/", with: "-"))
		panel.beginSheetModal(for: window) { response in
			guard response == .OK, let destination = panel.url else { return }
			exportTask = Task {
				defer { exportTask = nil }
				do {
					guard store.root == root else { throw LibraryError.changed }
					let sources = try await store.compilationSources(for: selection)
					guard store.root == root, !store.disconnected else { throw LibraryError.changed }
					try await save(request, title: title, sources: sources, root: root,
						destination: destination, window: window)
					if format == .brf, let first = sources.first {
						settings.rememberBRF(request.options.brf, for: first.language)
					}
					dismiss()
				} catch is CancellationError {
					return
				} catch {
					if !Task.isCancelled { store.failure = error.localizedDescription }
				}
			}
		}
	}

	private func save(_ request: CompilationExportSettings.Request, title: String,
					sources: [CompilationSource], root: URL, destination: URL, window: NSWindow) async throws {
		let folders = settings.projectFolders
		let access = request.mayCopyFiles ? folders.writeAccess(for: destination) : nil
		defer { withExtendedLifetime(access) {} }
		do {
			try await request.write(title: title, sources: sources, root: root,
				to: destination, canWriteCompanion: access != nil)
		} catch is CompilationFileWriter.CompanionAccessRequired {
			try Task.checkCancellation()
			guard let folder = try await folders.chooseExportDestination(for: destination, in: window)
				else { throw CancellationError() }
			defer { folder.stopAccessingSecurityScopedResource() }
			guard store.root == root, !store.disconnected else { throw LibraryError.changed }
			// Rebuild the paths now that existing companion folders are visible to the sandbox.
			try await request.write(title: title, sources: sources, root: root,
				to: destination, canWriteCompanion: true)
		}
	}

	private var finishEditingWithEscape: (() -> Void)? {
		guard editing else { return nil }
		return {
			selected = nil
			editing = false
			store.announceMovement(String(localized: "Done Editing"))
		}
	}

	private func move(_ url: URL, step: DocumentStep) {
		if let target = selection.move(url, step: step) { announce(target) }
	}

	private func announce(_ placement: DocumentPlacement) {
		store.announceMovement(placement.message(root: store.root, library: store.storage.name))
	}
}
