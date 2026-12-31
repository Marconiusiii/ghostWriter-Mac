import SwiftUI
import UniformTypeIdentifiers

@MainActor struct MissingResourcesView: View {
	@Observable final class Selection {
		var source: String
		init(_ source: String) { self.source = source }
	}

	let items: [String]
	@Bindable var selection: Selection

	var body: some View {
		Picker("Missing Image", selection: $selection.source) {
			ForEach(items, id: \.self) { source in
				Text(verbatim: source).tag(source)
			}
		}
		.pickerStyle(.menu)
		.ghostControl()
		.frame(width: GhostSize.settings)
	}

	typealias Images = DocumentAssets.Images

	static func reviewImport(_ resources: DocumentAssets.Collection, source: URL, window: NSWindow,
							settings: AppSettings) async -> Images? {
		if !resources.outside.isEmpty {
			let alert = NSAlert()
			alert.messageText = String(localized: "Include images outside the document folder or website for \(source.lastPathComponent)?")
			alert.informativeText = resources.outside.sorted().joined(separator: "\n")
			alert.addButton(withTitle: String(localized: "Include Images"))
			alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
			guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return nil }
		}
		guard !resources.missing.isEmpty else { return [:] }
		return await locate(resources.missing, window: window, settings: settings, document: source, external: true)
	}

	// No file is changed by locating an image. The writer chooses separately
	// whether the selection should become a permanent Library attachment.
	static func locate(_ missing: Set<String>, window: NSWindow, settings: AppSettings,
					document: URL?, external: Bool) async -> Images? {
		var pending = missing
		var found: Images = [:]
		var failed = false
		while !pending.isEmpty {
			guard window.isVisible, !Task.isCancelled else { return nil }
			let items = pending.sorted()
			let alert = NSAlert()
			alert.messageText = items.count == 1 ? String(localized: "Could not load \(items[0]).") : String(localized: "Could not load \(items.count) images.")
			if failed { alert.informativeText = String(localized: "Choose a readable JPEG, PNG, or SVG image or its containing folder.") }
			let selection = Selection(items[0])
			if items.count > 1 {
				let picker = MissingResourcesView(items: items, selection: selection).ghostTheme(settings)
				let host = NSHostingView(rootView: picker)
				host.setFrameSize(host.fittingSize)
				alert.accessoryView = host
			}
			alert.addButton(withTitle: String(localized: "Locate Image..."))
			alert.addButton(withTitle: String(localized: "Choose Containing Folder..."))
			alert.addButton(withTitle: String(localized: "Retry"))
			alert.addButton(withTitle: String(localized: "Continue Without Missing Files"))
			alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
			let response = await alert.beginSheetModal(for: window)
			let action = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
			let requested = pending
			let resolved: Images
			switch action {
			case 0, 1:
				let source = selection.source
				let panel = NSOpenPanel()
				panel.title = action == 0 ? String(localized: "Locate \(source)") : String(localized: "Choose Containing Folder")
				panel.canChooseFiles = action == 0
				panel.canChooseDirectories = action == 1
				panel.allowsMultipleSelection = false
				panel.canCreateDirectories = false
				if action == 0 { panel.allowedContentTypes = [.jpeg, .png, .svg] }
				if external { panel.directoryURL = document?.deletingLastPathComponent() }
				guard await panel.beginSheetModal(for: window) == .OK, let chosen = panel.url else { continue }
				defer { chosen.stopAccessingSecurityScopedResource() }
				resolved = await Task.detached(priority: .userInitiated) {
					if action == 1 { return DocumentAssets.locate(requested, in: chosen) }
					guard let image = ExportImageResource.readImage(chosen, budget: .init()) else { return Images() }
					return [source: image]
				}.value
			case 2:
				guard let document else { failed = true; continue }
				let project = ProjectResourceResolver.Project(document: document, folders: settings.projectFolders.folders,
					websiteRoot: settings.websiteRoots.root(for: document))
				resolved = await Task.detached(priority: .userInitiated) {
					if external { return DocumentAssets.collect(requested, project: project).images }
					var result: Images = [:]
					let budget = ExportImageResource.Budget()
					for source in requested {
						result[source] = ExportImageResource.resolveManagedAsset(source: source,
							sourceDirectory: document.deletingLastPathComponent(), budget: budget)
					}
					return result
				}.value
			case 3: return found
			default: return nil
			}
			failed = resolved.isEmpty
			found.merge(resolved) { _, new in new }
			pending.subtract(resolved.keys)
		}
		return found
	}

	static func repair(_ images: Images, text: String, library: URL, store: DocumentStore,
					window: NSWindow) async throws -> String? {
		let alert = NSAlert()
		alert.messageText = String(localized: "Save the located images in the Library?")
		alert.informativeText = String(localized: "Saving updates the image references in \(library.lastPathComponent).")
		alert.addButton(withTitle: String(localized: "Save Images"))
		alert.addButton(withTitle: String(localized: "Use Once"))
		alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
		switch await alert.beginSheetModal(for: window) {
		case .alertFirstButtonReturn:
			let plan = try await Task.detached(priority: .userInitiated) { try DocumentAssets.Plan(text, images: images) }.value
			try store.repairImages(plan, in: library)
			return try String(contentsOf: library, encoding: .utf8)
		case .alertSecondButtonReturn: return text
		default: return nil
		}
	}
}
