import SwiftUI

struct WordStylesheetCommands {
	let startImport: () -> Void
	let selection: WordStylesheetLoader.Choice?
	let canSetDefault: Bool
	let perform: (WordStylesheetAction) -> Void
}

extension FocusedValues {
	@Entry var wordStylesheets: WordStylesheetCommands?
}

enum WordStylesheetAction: String {
	case rename = "Rename"
	case duplicate = "Duplicate"
	case delete = "Delete"
	case reveal = "Show in Finder"
	case use = "Set as Default"
}

struct WordStylesheetActions: View {
	let commands: WordStylesheetCommands
	var shortcuts = false

	var body: some View {
		if commands.canSetDefault {
			Button("Set as Default") { commands.perform(.use) }
		}
		if let entry = commands.selection {
			if entry.error == nil {
				Button("Duplicate…") { commands.perform(.duplicate) }
					.keyboardShortcut(shortcuts ? KeyboardShortcut("d") : nil)
			}
			if entry.builtIn == nil {
				Button("Rename…") { commands.perform(.rename) }
				Button("Show in Finder") { commands.perform(.reveal) }
				Button("Delete…", role: .destructive) { commands.perform(.delete) }
					.keyboardShortcut(shortcuts ? KeyboardShortcut(.delete, modifiers: .command) : nil)
			}
		}
	}
}

struct WordStylesheetSheet: View {
	struct Request: Identifiable {
		let id = UUID()
		let action: WordStylesheetAction
		let entry: WordStylesheetLoader.Choice
		let root: URL
		let cloud: Bool
	}

	let request: Request
	let submit: (String) async throws -> Void
	@Environment(AppSettings.self) private var settings
	@Environment(\.dismiss) private var dismiss
	@State private var name: String
	@State private var saving = false
	@State private var error: String?

	init(request: Request, submit: @escaping (String) async throws -> Void) {
		self.request = request
		self.submit = submit
		_name = State(initialValue: request.action == .duplicate ? String(localized: "\(request.entry.name) Copy") : request.entry.baseName)
	}

	private var title: String { String(localized: "\(NSLocalizedString(request.action.rawValue, comment: "")) Word Stylesheet") }

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text(title).ghostHeading()
			if request.action == .delete {
				Text("Are you sure you want to delete “\(request.entry.name)”?")
				Text(request.cloud
					? "This will permanently delete the stylesheet from iCloud and all devices using this Library."
					: "This will permanently delete the stylesheet from your Library.")
				if request.entry.filename == settings.wordStylesheet {
					Text("Word exports will use Standard Word output.")
				}
			} else {
				LabeledContent("Stylesheet Name") {
					TextField("Stylesheet Name", text: $name).labelsHidden().ghostField()
				}
			}
			if let error { Text(verbatim: error) }
			HStack(spacing: GhostSpace.row) {
				Spacer()
				if request.action == .delete {
					Button("Cancel", role: .cancel) { dismiss() }.ghostPrimary().keyboardShortcut(.defaultAction)
					Button("Delete Stylesheet", role: .destructive, action: save).buttonStyle(.bordered)
				} else {
					Button("Cancel") { dismiss() }.ghostSecondary().keyboardShortcut(.cancelAction)
					Button(NSLocalizedString(request.action.rawValue, comment: ""), action: save).ghostPrimary().keyboardShortcut(.defaultAction)
				}
			}
		}
		.frame(width: GhostSize.settings, alignment: .leading)
		.fixedSize(horizontal: false, vertical: true)
		.disabled(saving)
		.interactiveDismissDisabled(saving)
		.onExitCommand { if !saving { dismiss() } }
		.ghostSheet(title)
	}

	private func save() {
		guard !saving else { return }
		saving = true
		Task {
			defer { saving = false }
			do {
				try await submit(name)
				dismiss()
			} catch { self.error = error.localizedDescription }
		}
	}
}
