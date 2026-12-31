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

	var body: some View {
		Picker("Word Stylesheet", selection: $settings.wordStylesheet) {
			Text("Standard Word output").tag("")
			ForEach(choices) { choice in
				Text(verbatim: choice.name).tag(choice.filename)
			}
			if !settings.wordStylesheet.isEmpty && !choices.contains(where: { $0.id == settings.wordStylesheet }) {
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
			if let root, !NSWorkspace.shared.open(WordStylesheetLoader.directory(in: root)) {
				failure = String(localized: "Could not open Word Stylesheets. Check your Library folder in Finder.")
			}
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
			let updated = try await WordStylesheetLoader.choices(in: root)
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
