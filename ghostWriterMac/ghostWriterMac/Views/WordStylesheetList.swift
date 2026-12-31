import SwiftUI
import UniformTypeIdentifiers

struct WordStylesheetList: View {
	private typealias Loader = WordStylesheetLoader
	let library: DocumentStore
	@Environment(AppSettings.self) private var settings
	@Environment(\.controlActiveState) private var state
	@Binding var entries: [WordStylesheetLoader.Choice]
	@Binding var selection: String?
	@State private var request: WordStylesheetSheet.Request?
	@State private var importing = false
	@State private var importingRoot: URL?
	@State private var saving = false
	@State private var error: String?
	@State private var operationError: String?
	@State private var revision = UUID()

	private var defaultID: String { Loader.selectionID(settings.wordStylesheet, in: entries) }
	private var styles: [Loader.Choice] { Loader.combined(entries) }
	private var selected: Loader.Choice? { styles.first { $0.id == selection } }
	private var available: Bool { !library.disconnected && !library.working }
	private var idle: Bool { available && !saving && !importing && request == nil }

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			HStack {
				Text("Microsoft Word").ghostHeading()
				Spacer()
				if available {
					Button("Import Stylesheet…", action: startImport).ghostPrimary()
				}
			}
			if library.disconnected {
				Text("Reconnect your Library to manage Word stylesheets.")
			}
			if let error { Text(verbatim: error) }
			VStack(spacing: 0) {
				List(selection: $selection) {
					Section {
						row(nil)
						ForEach(Loader.bundled) { entry in row(entry) }
					} header: { Text("Built-in Styles").ghostHeading() }
					let personal = entries.filter { !$0.originalSample }
					if !personal.isEmpty {
						Section {
							ForEach(personal) { entry in row(entry) }
						} header: { Text("Custom Styles").ghostHeading() }
					}
				}
				.ghostList("Word Stylesheets")
				.contextMenu(forSelectionType: String.self) { ids in
					if idle, let id = ids.first, let commands = commands(for: id) {
						WordStylesheetActions(commands: commands)
					}
				}
				if available, let commands = commands(for: selection), commands.canSetDefault || selected != nil {
					Divider()
					let styleActions = HStack(spacing: GhostSpace.row) {
						if commands.canSetDefault {
							Button("Set as Default") { commands.perform(.use) }.ghostSecondary()
						}
						if selected?.builtIn != nil {
							Button("Duplicate…") { commands.perform(.duplicate) }.ghostSecondary()
						} else if selected != nil {
							Button("Rename…") { commands.perform(.rename) }.ghostSecondary()
						}
					}
					let reveal = Button("Show in Finder") { commands.perform(.reveal) }.ghostSecondary()
					ViewThatFits(in: .horizontal) {
						HStack(spacing: GhostSpace.row) {
							styleActions
							if selected != nil && selected?.builtIn == nil { reveal }
						}
						VStack(alignment: .leading, spacing: GhostSpace.row) {
							styleActions
							if selected != nil && selected?.builtIn == nil { reveal }
						}
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(GhostSpace.row)
				}
				if let theme = selected?.builtIn {
					Divider()
					ThemeDescription(text: theme.wordDescription)
				} else if selection == "" {
					Divider()
					ThemeDescription(text: String(localized: "Word’s standard fonts, headings and paragraph spacing."))
				}
			}
			.background(GhostPalette.panel)
			if let problem = selected?.error { Text(verbatim: problem) }
		}
		.padding(GhostSpace.margin)
		.frame(minWidth: GhostSize.settings, alignment: .topLeading)
		.foregroundStyle(GhostPalette.text)
		.ghostPage()
		.disabled(saving)
		.focusedSceneValue(\.wordStylesheets, idle ? commands(for: selection) : nil)
		.task(id: revision) { await refresh() }
		.onChange(of: library.root) {
			entries = []
			selection = nil
			revision = UUID()
		}
		.onChange(of: available) { revision = UUID() }
		.onChange(of: state) { if state == .key && idle { revision = UUID() } }
		.fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
			do {
				let source = try result.get()
				guard let root = importingRoot, root == library.root, available else { throw DocumentAvailability.busy }
				saving = true
				Task {
					defer { saving = false }
					do {
						let filename = try await Loader.add(source, in: root)
						changed(in: root, selecting: filename)
					} catch { operationError = error.localizedDescription }
				}
			} catch { operationError = error.localizedDescription }
		}
		.alert("Could not update Word stylesheets", isPresented: Binding(
			get: { operationError != nil }, set: { if !$0 { operationError = nil } }
		)) { Button("OK") {} } message: { Text(operationError ?? "") }
		.sheet(item: $request, onDismiss: { revision = UUID() }) { action in
			WordStylesheetSheet(request: action) { name in try await submit(action, name: name) }
		}
	}

	private func row(_ entry: Loader.Choice?) -> some View {
		let id = entry?.id ?? ""
		let name = entry?.name ?? String(localized: "Standard Word output")
		let status = entry?.error != nil ? String(localized: "Unavailable") : defaultID == id ? String(localized: "Default") : ""
		return Text(verbatim: status.isEmpty ? name : "\(name), \(status)")
			.ghostRow()
			.tag(id)
			.accessibilityActions {
				if idle, let commands = commands(for: id) { WordStylesheetActions(commands: commands) }
			}
	}

	private func commands(for id: String?) -> WordStylesheetCommands? {
		let target = styles.first { $0.id == id }
		guard id == nil || id == "" || target != nil else { return nil }
		return WordStylesheetCommands(startImport: startImport, selection: target,
			canSetDefault: id != nil && id != defaultID && target?.error == nil) { action in
			guard idle, let id else { return }
			selection = id
			error = nil
			if action == .use {
				if let target, target.builtIn == nil {
					do { _ = try Loader.file(target, in: library.root) }
					catch { operationError = error.localizedDescription; return }
				}
				settings.wordStylesheet = id
			} else if let target {
				guard target.builtIn == nil || action == .duplicate else { return }
				if action == .reveal {
					do {
						let file = try Loader.file(target, in: library.root)
						NSWorkspace.shared.activateFileViewerSelecting([file])
					} catch { operationError = error.localizedDescription }
				} else {
					request = .init(action: action, entry: target, root: library.root, cloud: library.storage.cloud)
				}
			}
		}
	}

	private func startImport() {
		guard idle else { return }
		error = nil
		importingRoot = library.root
		importing = true
	}

	private func submit(_ action: WordStylesheetSheet.Request, name: String) async throws {
		guard available, library.root == action.root else { throw DocumentAvailability.busy }
		let entry = action.entry
		let filename: String
		switch action.action {
		case .duplicate:
			if let theme = entry.builtIn {
				filename = try await Loader.add(theme.resource("json"), in: action.root, name: name)
			} else {
				let url = try Loader.file(entry, in: action.root)
				filename = try await Loader.add(url, in: action.root, name: name, original: entry)
			}
		case .rename:
			filename = try await Loader.rename(entry, to: name, in: action.root)
		case .delete:
			try await Loader.delete(entry, in: action.root)
			filename = ""
		default: return
		}
		if action.root == library.root, action.action != .duplicate, settings.wordStylesheet == entry.id {
			settings.wordStylesheet = filename
		}
		changed(in: action.root, selecting: action.action == .delete ? settings.wordStylesheet : filename)
	}

	private func changed(in root: URL, selecting filename: String) {
		NotificationCenter.default.post(name: Loader.changed, object: root)
		guard root == library.root else { return }
		selection = filename
		revision = UUID()
	}

	private func refresh() async {
		guard available else {
			entries = []
			selection = BuiltInExportTheme.find(settings.wordStylesheet)?.id ?? ""
			return
		}
		do {
			let choices = try await Loader.choices(in: library.root, installExample: false)
			try Task.checkCancellation()
			entries = choices
			if selection != "" && selected == nil {
				selection = styles.contains { $0.id == defaultID } ? defaultID : ""
			}
			error = nil
		} catch is CancellationError {
			return
		} catch {
			entries = []
			self.error = error.localizedDescription
		}
	}
}
