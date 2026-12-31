import SwiftUI

struct DocumentImportView: View {
	@Bindable var controller: DocumentImportController

	@State private var showingPowerPointOptions = false

	var body: some View {
		let store = controller.editors.store
		let hasPresentation = controller.sources.contains { DocumentImportFormat(source: $0) == .pptx }
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Import").ghostHeading()
			if controller.running {
				ProgressView(value: controller.sources.count == 1 ? nil : Double(controller.completed),
					total: Double(controller.sources.count)) {
					Text(controller.cancelling ? "Canceling Import..." : "Importing \(controller.currentFile)")
						.fixedSize(horizontal: false, vertical: true)
				} currentValueLabel: {
					Text("File \(controller.completed + 1) of \(controller.sources.count)")
				}
				.ghostControl()
			} else {
				if controller.sources.count == 1, let file = controller.sources.first {
					Text(verbatim: file.lastPathComponent)
						.fixedSize(horizontal: false, vertical: true)
				} else {
					Text("\(controller.sources.count) files selected")
				}
				Picker("Import To", selection: $controller.destination) {
					Text("ghostWriter Library").tag(DocumentImportController.Destination.library)
						.disabled(store.working || store.disconnected)
					Text("Folder on My Mac").tag(DocumentImportController.Destination.folder)
				}
				.pickerStyle(.menu)
				.ghostControl()
				if controller.destination == .library {
					Picker("Library Folder", selection: $controller.folder) {
						ForEach(store.directories, id: \.self) { folder in
							Text(verbatim: store.folderName(folder)).tag(folder)
						}
					}
					.pickerStyle(.menu)
					.ghostControl()
				}
				if controller.sources.contains(where: { DocumentImportFormat(source: $0) != .pptx }) {
					Toggle(hasPresentation ? "Include Local Images in Other Documents" : "Include Local Images",
						isOn: $controller.includeImages)
						.toggleStyle(.checkbox)
						.ghostControl()
				}
				if hasPresentation {
					Button("PowerPoint Options...") { showingPowerPointOptions = true }
						.ghostSecondary()
						.sheet(isPresented: $showingPowerPointOptions) {
							PowerPointImportOptionsView(settings: controller.editors.settings)
						}
				}
			}
			HStack(spacing: GhostSpace.row) {
				Spacer()
				Button("Cancel") { controller.cancel() }
					.keyboardShortcut(.cancelAction)
					.ghostSecondary()
					.disabled(controller.cancelling)
				if !controller.running {
					Button(controller.destination == .library ? "Import" : "Choose Folder...") { controller.submit() }
						.keyboardShortcut(.defaultAction)
						.ghostPrimary()
						.disabled(controller.destination == .library &&
							(store.working || store.disconnected || !store.directories.contains(controller.folder)))
				}
			}
		}
		.frame(width: GhostSize.settings)
		.ghostSheet(String(localized: "Import"))
	}
}
