import SwiftUI

struct CompilationExportView: View {
	let store: DocumentStore
	@Environment(\.dismiss) private var dismiss
	@Environment(AppSettings.self) private var settings
	@State private var htmlStyle: DocumentStyle?
	@State private var epubStyle: DocumentStyle? = .standard
	@State private var exportTask: Task<Void, Never>?
	@State private var selection: CompilationSelection
	@State private var name: String
	@State private var format = DocumentExportFormat.word
	@State private var expanded = Set<URL>()
	@State private var editing = false
	@State private var selected: URL?

	init(store: DocumentStore, selection: CompilationSelection) {
		self.store = store
		_selection = State(initialValue: selection)
		_name = State(initialValue: selection.directory == store.root ? store.storage.name : selection.directory.lastPathComponent)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Group {
				Text("Export Compilation").ghostHeading()
				LabeledContent("Document Name") {
					TextField("Document Name", text: $name, prompt: Text(""))
						.labelsHidden().ghostField()
				}
				Picker("Format", selection: $format) {
					ForEach(DocumentExportFormat.allCases, id: \.self) { format in
						Text(format.label).tag(format)
					}
				}
				.pickerStyle(.menu)
				.ghostControl()

				if supportsStylesheets {
					DocumentStylePicker(title: "Stylesheet", style: format == .html ? $htmlStyle : $epubStyle,
						inherited: format == .html ? settings.defaultStyle : nil) { store.failure = $0 }
						.pickerStyle(.menu)
						.ghostControl()
				}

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
								Button(step.rawValue) {
									if let selected { move(selected, step: step) }
								}
								.ghostSecondary()
								.disabled(selected.flatMap { selection.placement(for: $0, step: step) } == nil)
							}
						}
					}
				}
			}
			.disabled(exportTask != nil)

			HStack {
				Spacer()
				if exportTask != nil { ProgressView("Exporting…") }
				Button("Cancel") {
					if let exportTask { exportTask.cancel() }
					else { dismiss() }
				}
				.keyboardShortcut(editing ? nil : .cancelAction)
				.ghostSecondary()
				if supportsStylesheets && !editing && exportTask == nil {
					Button("Export…", action: export)
						.ghostPrimary()
						.keyboardShortcut(.defaultAction)
						.disabled(title.isEmpty || selection.includedDocuments.isEmpty)
				}
			}
		}
		.interactiveDismissDisabled(exportTask != nil)
		.ghostSheet("Export Compilation")
		.frame(width: GhostSize.compilationWidth)
		.onExitCommand(perform: finishEditingWithEscape)
	}

	private var supportsStylesheets: Bool { format == .html || format == .epub }
	private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

	private func export() {
		guard supportsStylesheets, !editing, exportTask == nil, let window = NSApp.keyWindow else { return }
		let title = title
		let selection = selection
		let root = store.root
		var options = DocumentExporter()
		options.format = format
		options.style = htmlStyle ?? settings.defaultStyle
		options.epubStyle = epubStyle ?? .standard
		options.usesSmartPunctuation = settings.usesSmartPunctuation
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
					try await CompilationFileWriter.write(title: title, sources: sources,
						to: destination, options: options)
					dismiss()
				} catch is CancellationError {
					return
				} catch {
					if !Task.isCancelled { store.failure = error.localizedDescription }
				}
			}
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
