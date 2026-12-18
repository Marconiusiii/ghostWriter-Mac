import SwiftUI
import UniformTypeIdentifiers

struct ExportSheet: View {
	let store: DocumentStore
	let url: URL?
	private var title: String { owner?.title ?? url?.libraryTitle ?? "Untitled" }
	private var details: DocumentDetails {
		owner?.details ?? url.map { store.metadata.details(for: $0) } ?? DocumentDetails()
	}
	var owner: EditorSession? = nil
	@Environment(AppSettings.self) private var settings
	@Environment(\.dismiss) private var dismiss
	@State private var options = DocumentExporter()
	@State private var exporting = false

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Export \(title)").ghostHeading()
			Picker("Format", selection: $options.format) {
				ForEach(DocumentExportFormat.allCases, id: \.self) { format in
					Text(format.label).tag(format)
				}
			}
			.pickerStyle(.menu)
			.ghostControl()

			switch options.format {
			case .markdown:
				EmptyView()
			case .plainText:
				Picker("Thematic Separator", selection: $options.separator) {
					ForEach(ThematicSeparator.allCases) { separator in
						Text(separator.label).tag(separator)
					}
				}
				.pickerStyle(.menu)
				.ghostControl()
			case .html:
				HTMLExportOptions(options: $options, reportError: reportError)
			}

			if exporting { ProgressView("Exporting...") }
			SheetButtons(action: "Export...") { export() }
		}
		.disabled(exporting)
		.interactiveDismissDisabled(exporting)
		.ghostSheet("Export")
		.onAppear {
			options.style = details.style ?? settings.defaultStyle
		}
	}

	private func reportError(_ message: String) {
		if let owner { owner.failure = message } else { store.failure = message }
	}

	private func export() {
		guard !exporting, let window = NSApp.keyWindow else { return }
		let request = options
		let panel = NSSavePanel()
		panel.allowedContentTypes = [request.format.contentType]
		panel.nameFieldStringValue = request.format.filename(for: title)
		panel.beginSheetModal(for: window) { result in
			guard result == .OK, let target = panel.url else { return }
			let session = owner ?? url.flatMap { store.session(for: $0) }
			if store.disconnected, owner == nil || owner?.libraryURL != nil {
				reportError(DocumentAvailability.unavailable.localizedDescription)
				return
			}
			let source = session?.url ?? url
			let language = details.language
			let name = title
			let snapshot = session?.buffer.exportData
			exporting = true
			Task {
				defer { exporting = false }
				do {
					try await Task.detached(priority: .userInitiated) {
						try request.write(source: source, to: target, language: language, snapshot: snapshot, title: name)
					}.value
					dismiss()
				} catch {
					reportError(error.localizedDescription)
				}
			}
		}
	}
}
