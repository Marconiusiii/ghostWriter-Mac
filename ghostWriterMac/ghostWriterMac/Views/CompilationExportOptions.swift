import SwiftUI

struct CompilationExportOptions: View {
	let store: DocumentStore
	@Binding var options: CompilationExportSettings.Options
	@Environment(AppSettings.self) private var settings

	var body: some View {
		@Bindable var settings = settings
		let format = options.exporter.format
		VStack(alignment: .leading, spacing: GhostSpace.row) {
			Text("\(format.label) Export Options").ghostHeading()
			if [.markdown, .word, .pdf, .epub].contains(format) {
				Toggle("Preserve Individual Document Heading Structure", isOn: $options.preservesHeadings)
					.toggleStyle(.checkbox)
					.ghostControl()
			}
			if format == .word || format == .pdf {
				Toggle("Start Each Document on a New Page", isOn: $options.startsOnNewPages)
					.toggleStyle(.checkbox)
					.ghostControl()
			}
			switch format {
			case .markdown:
				// The Markdown writer always carries local images and linked files with the document.
				EmptyView()
			case .plainText:
				HorizontalSeparatorPicker(selection: $settings.thematicSeparator)
			case .html:
				HTMLExportOptions(options: $options.exporter) { store.failure = $0 }
			case .word:
				WordExportOptions(root: store.disconnected ? nil : store.root, settings: settings)
			case .powerPoint:
				PowerPointExportOptions(store: store.presentationStyles) {
					StylerWindow.show(library: store, settings: settings)
				}
			case .pdf:
				PDFExportOptions(includesTableOfContents: $options.exporter.includesTableOfContents,
					usesSmartPunctuation: $settings.usesSmartPunctuation)
			case .epub:
				EPUBExportOptions(style: $options.exporter.epubStyle,
					usesSmartPunctuation: $settings.usesSmartPunctuation) { store.failure = $0 }
			case .brf:
				BRFExportOptions(options: $options.exporter.brf)
			case .eBraille:
				EBrailleExportOptions(metadata: $options.exporter.eBraille)
			}
		}
	}
}
