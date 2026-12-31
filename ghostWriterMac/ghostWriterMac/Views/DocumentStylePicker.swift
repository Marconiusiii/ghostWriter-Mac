import SwiftUI
import UniformTypeIdentifiers

struct DocumentStylePicker: View {
	let title: LocalizedStringKey
	@Binding var style: DocumentStyle?
	var inherited: DocumentStyle?
	let reportError: (String) -> Void

	// Commands and sheets both use this picker, including menus outside a themed window.
	@AppStorage(AppSettings.stylesheetKey) private var saved = Data()

	var body: some View {
		let entries = DocumentStyle.entries(AppSettings.stylesheets(from: saved))
		let key = selection(in: entries)
		Picker(title, selection: Binding(get: { key }, set: { value in
			switch value {
			case .inherited: style = nil
			case .choose: chooseFile()
			default:
				if let entry = entries.first(where: { $0.id == value }) { style = entry.style }
			}
		})) {
			if let inherited {
				let name = entries.first { $0.id == inherited.key }?.name ?? inherited.name
				Text("Default (\(name))").tag(DocumentStyle.Key.inherited)
			}
			ForEach(entries) { entry in
				Text(verbatim: entry.name).tag(entry.id)
			}
			if key == .external, let style {
				Text(verbatim: style.name).tag(DocumentStyle.Key.external)
			}
			Text("Custom…").tag(DocumentStyle.Key.choose)
		}
	}

	private func selection(in entries: [DocumentStyle.Entry]) -> DocumentStyle.Key {
		guard let style else { return .inherited }
		return entries.contains(where: { $0.id == style.key }) ? style.key : .external
	}

	private func chooseFile() {
		guard let window = NSApp.keyWindow else { return }
		let panel = NSOpenPanel()
		panel.title = String(localized: "Choose Stylesheet")
		panel.allowedContentTypes = [UTType(filenameExtension: "css") ?? .plainText]
		panel.canChooseDirectories = false
		panel.allowsMultipleSelection = false
		panel.beginSheetModal(for: window) { response in
			guard response == .OK, let url = panel.url else { return }
			Task {
				do {
					let file = try await Task.detached(priority: .userInitiated) {
						try CustomStylesheet(url: url)
					}.value
					style = .custom(file)
				} catch { reportError(error.localizedDescription) }
			}
		}
	}
}
