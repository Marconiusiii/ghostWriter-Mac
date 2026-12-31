import AppKit
import Observation

// Resolve the current URL at the time of the action. An open file or one
// of its parent folders may be moved while an editor sheet is visible.
enum EditorSheet: Identifiable {
	case document, saveToLibrary, rename, export, outline, jumpToLine, wordCount, language
	var id: Self { self }
}

@MainActor @Observable final class EditorSession: Identifiable {
	let id = UUID()
	let headings = EditorHeadingNavigation()
	let render = RenderSession()
	let status: EditorStatusController
	let buffer: EditorDocumentBuffer
	@ObservationIgnored weak var markdownEditor: NSTextView?
	@ObservationIgnored var externalDocument: ExternalMarkdownDocument?
	@ObservationIgnored var editedStateChanged: ((Bool) -> Void)?
	private var positions: EditorPositionStore?
	private var metadata: DocumentLibraryMetadataStore?
	private let externalLanguages: ExternalDocumentLanguageStore?
	private var localDetails = DocumentDetails()
	private let autosave = EditorSaveController()
	private(set) var closed = false
	@ObservationIgnored private var refresh: Task<Void, Never>?
	@ObservationIgnored private var reportedExternalChange = false
	var cloudDisconnected = false
	@ObservationIgnored var canSaveLibraryFile: ((URL) -> Bool)?

	func disconnectCloud() {
		guard !cloudDisconnected else { return }
		autosave.cancel()
		localDetails = details
		metadata = nil
		positions = nil
		cloudDisconnected = true
		refresh?.cancel()
	}

	func resumeCloud(positions: EditorPositionStore, metadata: DocumentLibraryMetadataStore) {
		guard cloudDisconnected, !closed else { return }
		self.positions = positions
		self.metadata = metadata
		cloudDisconnected = false
		if buffer.dirty {
			// The normal coordinated save still checks the original bytes for a conflict.
			autosave.schedule { [weak self] in self?.save() }
		} else {
			checkForExternalChanges()
		}
	}

	// Keep a sheet on its originating window even when the sheet becomes key.
	private(set) var sheetInRender = false
	var sheet: EditorSheet? {
		didSet { if sheet == nil { sheetInRender = false } }
	}
	func present(_ item: EditorSheet, inRender: Bool) {
		guard sheet == nil else { return }
		sheetInRender = inRender
		sheet = item
	}

	var failure: String?
	var pendingOpen: URL?
	@ObservationIgnored var librarySaveCompletion: ((Bool) -> Void)?
	let draftTitle: String
	var url: URL? { buffer.location.url }
	var externalURL: URL? {
		guard case .external(let file) = buffer.location else { return nil }
		return file
	}
	var libraryURL: URL? { buffer.location.libraryURL }
	var title: String { url?.libraryTitle ?? draftTitle }

	var details: DocumentDetails {
		guard let libraryURL, let metadata else { return localDetails }
		return metadata.details(for: libraryURL)
	}

	func setLanguage(_ tag: String) {
		if let libraryURL, let metadata {
			metadata.setLanguage(tag, for: libraryURL)
		} else {
			localDetails.language = tag
			if let externalURL { externalLanguages?.save(tag, for: externalURL) }
		}
		render.scheduleUpdate(self)
	}

	func setStyle(_ style: DocumentStyle?) {
		if let libraryURL, let metadata {
			metadata.setStyle(style, for: libraryURL)
		} else {
			localDetails.style = style
		}
	}

	init(location: EditorDocumentLocation, positions: EditorPositionStore? = nil,
		metadata: DocumentLibraryMetadataStore? = nil, externalLanguages: ExternalDocumentLanguageStore? = nil,
		text: String = "", draftTitle: String = String(localized: "Untitled")) throws {
		self.draftTitle = draftTitle
		self.externalLanguages = externalLanguages
		self.positions = positions
		self.metadata = metadata
		let position = location.url.flatMap { positions?.position(for: $0) } ?? 0
		buffer = try EditorDocumentBuffer(location: location, position: position, text: text)
		status = EditorStatusController(buffer: buffer)
		if case .external(let file) = location, let externalLanguages {
			localDetails.language = externalLanguages.language(for: file)
		}
	}

	func applyImageReferences(_ plan: DocumentAssets.Plan) {
		guard !plan.edits.isEmpty else { return }
		let selection = plan.selection(buffer.selection)
		if let editor = markdownEditor, editor.string == plan.original {
			let ranges = plan.edits.map { NSValue(range: $0.range) }
			if editor.shouldChangeText(inRanges: ranges, replacementStrings: plan.edits.map(\.value)) {
				editor.textStorage?.beginEditing()
				for edit in plan.edits.reversed() {
					editor.textStorage?.replaceCharacters(in: edit.range, with: edit.value)
				}
				editor.textStorage?.endEditing()
				editor.didChangeText()
			}
			editor.setSelectedRange(selection)
		}
		buffer.selection = selection
		autosave.cancel()
		refresh?.cancel()
		headings.invalidate()
		status.textChanged()
	}

	func adoptFile(_ location: EditorDocumentLocation, text: String, positions: EditorPositionStore,
					metadata: DocumentLibraryMetadataStore? = nil, document: ExternalMarkdownDocument? = nil) {
		self.positions = positions
		self.metadata = metadata
		externalDocument = document
		buffer.adoptFile(location, text: text)
		if let url {
			positions.save(position: buffer.position, for: url)
			if case .external = location {
				externalLanguages?.save(localDetails.language, for: url)
			}
			metadata?.setLanguage(localDetails.language, for: url)
			metadata?.setStyle(localDetails.style, for: url)
			metadata?.recordOpened(url)
		}
		editedStateChanged?(false)
	}

	func recoverCopy(to destination: URL) throws -> Bool {
		guard let source = libraryURL else { throw LibraryError.invalidLocation }
		let result = try DocumentAssets.recover(buffer.currentText, from: source, to: destination) { text in
			try CoordinatedFileAccess.write(destination) {
				try Data(text.utf8).write(to: $0, options: .withoutOverwriting)
			}
		}
		refresh?.cancel()
		reportedExternalChange = false
		applyImageReferences(result.plan)
		buffer.adoptFile(.library(destination), text: result.plan.text)
		if !cloudDisconnected { render.sourceChanged(self) }
		return result.incomplete
	}

	func renderDocument(settings: AppSettings, explicit: Bool = true) {
		render.render(self, settings: settings,
						fontSize: NSFont.preferredFont(forTextStyle: .body).pointSize, explicit: explicit)
	}

	func changed() {
		guard !closed else { return }
		if libraryURL != nil && !cloudDisconnected { autosave.schedule { [weak self] in self?.save() } }
		if buffer.dirty {
			if libraryURL == nil { editedStateChanged?(true) }
			render.scheduleUpdate(self)
		}
	}

	// Closing a window or quitting must never implicitly overwrite an external file.
	func prepareToClose() -> Bool {
		guard libraryURL != nil || !buffer.dirty else { return false }
		return save()
	}

	@discardableResult
	func save(using access: ProjectFolder.Access? = nil) -> Bool {
		guard !closed else { return true }
		autosave.cancel()
		guard let url else { return !buffer.dirty }
		if externalDocument?.fromProject == true && buffer.dirty {
			guard access?.permitsSaving(url) == true else { return false }
		}
		if buffer.dirty && (cloudDisconnected || (libraryURL != nil && canSaveLibraryFile?(url) == false)) {
			failure = String(localized: "iCloud Drive is unavailable. Choose Save a Copy to save your edits on this Mac.")
			return false
		}
		do {
			if buffer.dirty { refresh?.cancel() }
			try withExtendedLifetime(access) { try buffer.save() }
			editedStateChanged?(false)
			positions?.save(position: buffer.position, for: url)
			return true
		} catch {
			if externalDocument != nil, case LibraryError.changed = error {
				failure = String(localized: "This file changed on disk. Use Export to save your edits as a separate Markdown file.")
				return false
			}
			failure = String(localized: "Could not save \(url.libraryTitle). \(error.localizedDescription)") +
				(error is LibraryError ? "" : String(localized: " Check available disk space and file permissions."))
			return false
		}
	}

	func finish() {
		autosave.cancel()
		refresh?.cancel()
		status.stop()
		headings.detach()
		render.closePreview()
		closed = true
		buffer.readText = nil
		editedStateChanged = nil
		externalDocument = nil
	}
}

extension EditorSession {
	func checkForExternalChanges() {
		guard !reportedExternalChange, !cloudDisconnected else { return }
		refresh?.cancel()
		guard let file = libraryURL else { return }
		refresh = Task { [weak self] in
			let result = await Task.detached { Result { try CoordinatedFileAccess.read(file) } }.value
			guard !Task.isCancelled, let self, !closed, !cloudDisconnected, file == url,
					failure == nil else { return }
			switch result {
			case .success(let data):
				guard buffer.differsFromSaved(data) else { return }
				reportedExternalChange = true
				failure = buffer.dirty ? LibraryError.changed.localizedDescription :
					String(localized: "This document changed in iCloud. Close and reopen it to read the latest version.")
			case .failure(let error):
				failure = String(localized: "Could not refresh \(file.libraryTitle). \(error.localizedDescription) Check iCloud Drive.")
			}
		}
	}
}
