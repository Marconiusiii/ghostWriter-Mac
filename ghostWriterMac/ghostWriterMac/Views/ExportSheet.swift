import SwiftUI
import UniformTypeIdentifiers

struct ExportSheet: View {
    let store: DocumentStore
    let url: URL
    var owner: EditorSession? = nil
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var options = DocumentExporter()
    @State private var exporting = false

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Export \(url.libraryTitle)").ghostHeading()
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
            options.style = store.metadata.details(for: url).style ?? settings.defaultStyle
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
        panel.nameFieldStringValue = request.format.filename(for: url.libraryTitle)
        panel.beginSheetModal(for: window) { result in
            guard result == .OK, let target = panel.url else { return }
            guard !store.disconnected else {
                reportError(DocumentAvailability.unavailable.localizedDescription)
                return
            }
            guard store.flush(url) else {
                if owner == nil { dismiss() }
                return
            }
            let source = url
            let language = store.metadata.details(for: source).language
            exporting = true
            Task {
                defer { exporting = false }
                do {
                    try await Task.detached(priority: .userInitiated) {
                        try request.write(source: source, to: target, language: language)
                    }.value
                    dismiss()
                } catch {
                    reportError(error.localizedDescription)
                }
            }
        }
    }
}
