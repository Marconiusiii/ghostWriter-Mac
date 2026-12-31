import SwiftUI

struct NewPresentationStyleView: View {
	enum Mode: String { case create = "New Style", duplicate = "Duplicate Style", rename = "Rename Style" }
	struct Request: Identifiable {
		let id = UUID()
		let mode: Mode
		let source: PresentationStyleFile
		let root: URL?
	}

	let request: Request
	let store: PresentationStyleStore
	let completed: (PresentationStyleFile) -> Void
	@State private var name: String
	@State private var base: String
	@State private var saving = false
	@State private var error: String?
	@Environment(\.dismiss) private var dismiss

	init(request: Request, store: PresentationStyleStore, completed: @escaping (PresentationStyleFile) -> Void) {
		self.request = request
		self.store = store
		self.completed = completed
		_name = State(initialValue: request.mode == .rename ? request.source.name : "")
		_base = State(initialValue: request.source.id)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text(NSLocalizedString(request.mode.rawValue, comment: "")).ghostHeading()
			LabeledContent("Style Name") {
				TextField("Style Name", text: $name).labelsHidden().ghostField()
			}
			if request.mode != .rename {
				Picker("Based On", selection: $base) {
					ForEach(store.entries) { entry in Text(verbatim: entry.displayName).tag(entry.id) }
				}
				.pickerStyle(.menu)
				.ghostControl()
			}
			if let error { Text(error) }
			HStack {
				Spacer()
				Button("Cancel") { dismiss() }.ghostSecondary().keyboardShortcut(.cancelAction)
				Button(request.mode == .create ? "Continue" : request.mode == .rename ? "Rename" : "Duplicate", action: submit)
					.ghostPrimary().keyboardShortcut(.defaultAction)
			}
		}
		.disabled(saving)
		.interactiveDismissDisabled(saving)
		.ghostSheet(NSLocalizedString(request.mode.rawValue, comment: ""))
	}

	private func submit() {
		let previous = request.mode == .rename ? request.source : nil
		guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
			error = String(localized: "Enter a style name.")
			return
		}
		guard store.validName(name, renaming: previous?.id) else {
			error = String(localized: "This style name is in use. Choose another name.")
			return
		}
		guard request.root == store.root, let source = store.entries.first(where: { $0.id == base }) else {
			error = String(localized: "The style is unavailable. Reopen Styler and choose another style.")
			return
		}
		if request.mode == .create {
			dismiss()
			completed(PresentationStyleFile(name: name.trimmingCharacters(in: .whitespacesAndNewlines), style: source.style))
			return
		}
		saving = true
		Task {
			defer { saving = false }
			do {
				let entry = try await store.save(source.style, name: name, replacing: previous)
				dismiss()
				completed(entry)
			} catch { self.error = error.localizedDescription }
		}
	}
}
