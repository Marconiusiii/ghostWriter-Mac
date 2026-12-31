import SwiftUI

struct HorizontalSeparatorPicker: View {
	@Binding var selection: ThematicSeparator

	var body: some View {
		Picker("Horizontal Separator", selection: $selection) {
			ForEach(ThematicSeparator.allCases) { separator in
				Text(separator.label).tag(separator)
			}
		}
		.pickerStyle(.menu)
		.ghostControl()
	}
}

struct WordExportOptions: View {
	let root: URL?
	@Bindable var settings: AppSettings
	@State private var choices: [WordStylesheetLoader.Choice] = []
	@State private var failure: String?
	@State private var ready = false
	@State private var revision = UUID()

	private var selection: String {
		WordStylesheetLoader.selectionID(settings.wordStylesheet, in: choices)
	}

	var body: some View {
		let available = WordStylesheetLoader.combined(choices)
		Picker("Word Stylesheet", selection: Binding(get: { selection }, set: { settings.wordStylesheet = $0 })) {
			Text("Standard Word output").tag("")
			ForEach(available) { choice in
				Text(verbatim: choice.name).tag(choice.filename)
			}
			if !selection.isEmpty && !available.contains(where: { $0.id == selection }) {
				Text(verbatim: settings.wordStylesheet).tag(settings.wordStylesheet)
			}
		}
		.pickerStyle(.menu)
		.ghostControl()
		.task(id: revision) { await refresh() }
		.onChange(of: root) { revision = UUID() }
		.onReceive(NotificationCenter.default.publisher(for: WordStylesheetLoader.changed)) { change in
			guard change.object as? URL == root else { return }
			revision = UUID()
		}
		.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
			revision = UUID()
		}

		Button("Show Stylesheets in Finder") {
			guard let root else { return }
			do {
				let folder = try WordStylesheetLoader.personalFolder(in: root)
				if NSWorkspace.shared.open(folder) { return }
				failure = String(localized: "Could not open Word Stylesheets. Check your Library folder in Finder.")
			} catch { failure = error.localizedDescription }
		}
		.ghostControl()
		.disabled(!ready)

		if let failure {
			Text(verbatim: failure)
		} else if let error = choices.first(where: { $0.id == settings.wordStylesheet })?.error {
			Text(verbatim: error)
		}
		HorizontalSeparatorPicker(selection: $settings.thematicSeparator)
		Toggle("Use Smart Punctuation", isOn: $settings.usesSmartPunctuation)
			.toggleStyle(.checkbox)
			.ghostControl()
	}

	private func refresh() async {
		ready = false
		choices = []
		failure = nil
		guard let root else { return }
		do {
			let updated = try await WordStylesheetLoader.choices(in: root, installExample: false)
			try Task.checkCancellation()
			choices = updated
			ready = true
		} catch is CancellationError {
			return
		} catch {
			failure = error.localizedDescription
		}
	}
}
