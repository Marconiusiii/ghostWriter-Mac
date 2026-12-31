import SwiftUI
import UniformTypeIdentifiers

struct ExportSheet: View {
	let store: DocumentStore
	let url: URL?
	private var title: String { owner?.title ?? url?.libraryTitle ?? String(localized: "Untitled") }
	private var details: DocumentDetails {
		owner?.details ?? url.map { store.metadata.details(for: $0) } ?? DocumentDetails()
	}
	var owner: EditorSession? = nil
	@Environment(AppSettings.self) private var settings
	@Environment(\.dismiss) private var dismiss
	@State private var options = DocumentExporter()
	@State private var copyError: String?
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

			@Bindable var settings = settings
			switch options.format {
			case .markdown:
				EmptyView()
			case .eBraille:
				EBrailleExportOptions(metadata: $options.eBraille)
			case .brf:
				BRFExportOptions(options: $options.brf)
			case .powerPoint:
				PowerPointExportOptions(store: store.presentationStyles) {
					StylerWindow.show(library: store, settings: settings)
				}
			case .epub:
				EPUBExportOptions(style: $options.epubStyle, usesSmartPunctuation: $settings.usesSmartPunctuation,
					reportError: reportError)
			case .pdf:
				PDFExportOptions(includesTableOfContents: $options.includesTableOfContents,
					usesSmartPunctuation: $settings.usesSmartPunctuation)
			case .word:
				WordExportOptions(root: store.disconnected ? nil : store.root, settings: settings)
			case .plainText:
				HorizontalSeparatorPicker(selection: $settings.thematicSeparator)
			case .html:
				HTMLExportOptions(options: $options, reportError: reportError)
			}

			if exporting { ProgressView(options.copyingHTML ? "Copying…" : "Exporting...") }
			SheetButtons(action: options.copyingHTML ? String(localized: "Copy HTML") : String(localized: "Export..."), enabled: options.format != .eBraille || options.eBraille.validationMessage == nil) { export() }
		}
		.disabled(exporting)
		.interactiveDismissDisabled(exporting)
		.ghostSheet(String(localized: "Export"))
		.alert(copyError ?? "", isPresented: Binding(get: { copyError != nil }, set: { if !$0 { copyError = nil } })) {
			Button("OK") { copyError = nil }
		}
		.onAppear {
			options.brf = settings.brfOptions(for: details.language)
			options.setEBrailleDefaults(settings.eBrailleMetadataDefaults, language: details.language)
			options.style = settings.currentStyle(details.style ?? settings.defaultStyle)
		}
	}

	private func reportError(_ message: String) {
		if options.copyingHTML { copyError = message; return }
		if let owner { owner.failure = message } else { store.failure = message }
	}

	private func export() {
		guard !exporting, let window = NSApp.keyWindow else { return }
		var request = options
		settings.refreshStyles(in: &request)
		request.presentationStyle = store.presentationStyles.selected.style
		request.separator = settings.thematicSeparator
		request.usesSmartPunctuation = settings.usesSmartPunctuation
		let stylesheet = settings.wordStylesheet
		let parent = window.sheetParent ?? window
		func submit(_ target: URL?) {
			let session = owner ?? url.flatMap { store.session(for: $0) }
			if session?.cloudDisconnected == true || (owner == nil && url.map { !store.containsItem($0) } == true) {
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
					if request.format == .word && !stylesheet.isEmpty {
						guard !store.disconnected || BuiltInExportTheme.find(stylesheet) != nil else { throw DocumentAvailability.unavailable }
						request.wordTheme = try await WordStylesheetLoader.loadSelection(stylesheet, in: store.root)
					}
					guard try await save(request, source: source, target: target, language: language,
						name: name, snapshot: snapshot, external: session?.externalURL, window: window) else { return }
					if request.format == .brf { settings.rememberBRF(request.brf, for: language) }
					dismiss()
					if request.copyingHTML {
						EditorAnnouncements.status(String(localized: "HTML copied to clipboard."), in: parent)
					}
				} catch {
					reportError(error.localizedDescription)
				}
			}
		}
		if request.copyingHTML {
			submit(nil)
			return
		}
		let panel = NSSavePanel()
		panel.allowedContentTypes = [request.format.contentType]
		panel.nameFieldStringValue = request.format.filename(for: title)
		panel.beginSheetModal(for: window) { result in
			guard result == .OK, let target = panel.url else { return }
			submit(target)
		}
	}

	private enum Plan: Sendable {
		case file(ExportResourceWriter)
		case clipboard(DocumentExporter.ClipboardHTML)

		var review: ExportResourceWriter.Review {
			switch self {
			case .file(let writer): writer.review
			case .clipboard(let html): html.review
			}
		}
	}

	private func save(_ request: DocumentExporter, source: URL?, target: URL?, language: String, name: String,
					snapshot: Data?, external: URL?, window: NSWindow) async throws -> Bool {
		let folders = settings.projectFolders
		let copiesPossible = request.format == .html && (request.localImages == .copy || request.includesLinkedFiles)
		var destinationAccess = copiesPossible ? target.flatMap { folders.writeAccess(for: $0) } : nil
		var temporaryFolder: URL?
		defer {
			temporaryFolder?.stopAccessingSecurityScopedResource()
			withExtendedLifetime(destinationAccess) {}
		}
		var recovered: DocumentAssets.Images = [:]
		var current = snapshot
		var handled = Set<String>()
		var offeredAccess = false
		while true {
			let project = [.html, .word, .pdf, .epub, .powerPoint, .eBraille].contains(request.format) ? external.map {
				ProjectResourceResolver.Project(document: $0, folders: folders.folders, websiteRoot: settings.websiteRoots.root(for: $0))
			} : nil
			let plan: Plan
			do {
				plan = try await Task.detached(priority: .userInitiated) { [current, recovered] in
					try await DocumentAssets.$selected.withValue(recovered) {
						guard let target else {
							return Plan.clipboard(try request.prepareClipboard(source: source, language: language,
								snapshot: current, title: name, project: project))
						}
						return Plan.file(try await request.prepareExport(source: source, to: target, language: language,
							snapshot: current, title: name, project: project))
					}
				}.value
			} catch EBrailleExportError.missingTactileGraphic(let path) {
				guard recovered[path] == nil else { throw EBrailleExportError.missingTactileGraphic(path) }
				guard let found = await MissingResourcesView.locate([path], window: window, settings: settings,
					document: source, external: external != nil) else { return false }
				guard let image = found[path] else { throw EBrailleExportError.missingTactileGraphic(path) }
				recovered[path] = image
				continue
			}
			let missing = plan.review.missingImages.subtracting(handled)
			if !missing.isEmpty {
				let original: Data
				if let current { original = current }
				else if let source { original = try CoordinatedFileAccess.read(source) }
				else { return false }
				guard let found = await MissingResourcesView.locate(missing, window: window,
					settings: settings, document: source, external: external != nil) else { return false }
				handled.formUnion(missing)
				if !found.isEmpty {
					let text = String(decoding: original, as: UTF8.self)
					if request.format == .html, external == nil, let library = source {
						guard let updated = try await MissingResourcesView.repair(found, text: text, library: library,
							store: store, window: window) else { return false }
						current = Data(updated.utf8)
						if updated != text { continue }
					}
					recovered.merge(found) { _, new in new }
					continue
				}
			}
			if case .file(let writer) = plan, let proposed = writer.folder, let target, destinationAccess == nil, temporaryFolder == nil {
				guard let folder = try await folders.chooseExportDestination(for: target, in: window) else { return false }
				temporaryFolder = folder
				// The sandbox may have hidden an existing companion folder before selection.
				if FileManager.default.fileExists(atPath: proposed.path) { continue }
			}
			var remaining = plan.review
			remaining.missing.subtract(handled.subtracting(recovered.keys))
			if remaining.required {
				switch await review(remaining, canRequest: !offeredAccess, window: window) {
				case .cancel: return false
				case .allow:
					offeredAccess = true
					guard let file = plan.review.needsAccess,
						await folders.pickFolder(containing: file, in: window) else { return false }
					if copiesPossible, let target { destinationAccess = folders.writeAccess(for: target) }
					continue
				case .proceed: break
				}
			}
			if let project, project.folders != folders.folders || project.websiteRoot != settings.websiteRoots.root(for: external) {
				throw DocumentExporter.Failure.accessChanged
			}
			if let destinationAccess, !folders.folders.contains(destinationAccess.current) {
				throw DocumentExporter.Failure.accessChanged
			}
			switch plan {
			case .clipboard(let html):
				try HTMLClipboard.copy(html.data)
			case .file(let writer):
				try await Task.detached(priority: .userInitiated) { try writer.write(reviewed: true) }.value
			}
			return true
		}
	}

	private enum ReviewChoice { case allow, proceed, cancel }

	private func review(_ review: ExportResourceWriter.Review, canRequest: Bool, window: NSWindow) async -> ReviewChoice {
		let alert = NSAlert()
		alert.messageText = String(localized: "Review Local Files")
		let missing = review.missing.sorted().map { String(localized: "Unavailable, \($0)") }
		let outside = review.outside.sorted().map { String(localized: "Outside the document folder or website, \($0)") }
		let items = missing + outside
		if !outside.isEmpty {
			alert.informativeText = String(localized: "The listed files are outside the document folder or website and will be included.")
		}
		let list = List(items, id: \.self) { item in
			Text(verbatim: item).ghostRow()
		}
		.ghostList("Local Files")
		.frame(width: GhostSize.settings, height: GhostSize.list)
		.ghostTheme(settings)
		let host = NSHostingView(rootView: list)
		host.setFrameSize(host.fittingSize)
		alert.accessoryView = host
		let allow = canRequest && review.needsAccess != nil
		if allow { alert.addButton(withTitle: String(localized: "Allow Folder Access...")) }
		let action = options.copyingHTML ? String(localized: "Copy HTML") : String(localized: "Export")
		let proceed = alert.addButton(withTitle: missing.isEmpty ? action : String(localized: "\(action) Without Missing Files"))
		let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
		cancel.keyEquivalent = "\u{1b}"
		if !outside.isEmpty { proceed.keyEquivalent = "" }
		let response = await alert.beginSheetModal(for: window)
		if allow && response == .alertFirstButtonReturn { return .allow }
		if response == (allow ? .alertSecondButtonReturn : .alertFirstButtonReturn) { return .proceed }
		return .cancel
	}
}
