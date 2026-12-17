import AppKit
import Observation

// Resolve the current URL at the time of the action. An open file or one
// of its parent folders may be moved while an editor sheet is visible.
enum EditorSheet: Identifiable {
    case document, newTab, rename, export, link, table, footnote, outline, jumpToLine, wordCount
    var id: Self { self }
}

@MainActor @Observable final class EditorSession: Identifiable {
    let id = UUID()
    let headings = EditorHeadingNavigation()
    let render = RenderSession()
    let status: EditorStatusController
    let buffer: EditorDocumentBuffer
    private let positions: EditorPositionStore
    private let autosave = EditorSaveController()
    private(set) var closed = false
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var reportedExternalChange = false
    var cloudDisconnected = false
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

    var linkText = ""
    @ObservationIgnored var finishInsertion: ((MarkdownInsertionCommand) -> Void)?
    @ObservationIgnored private var pendingInsertion: MarkdownInsertionCommand?

    func insert(_ command: MarkdownInsertionCommand) {
        pendingInsertion = command
        sheet = nil
    }

    func finishInsertionSheet() {
        defer {
            finishInsertion = nil
            pendingInsertion = nil
            linkText = ""
        }
        if let pendingInsertion { finishInsertion?(pendingInsertion) }
    }

    var failure: String?
    var pendingOpen: URL?
    var pendingMode: DocumentOpeningPreference?
    var url: URL { buffer.url }

    init(url: URL, positions: EditorPositionStore) throws {
        self.positions = positions
        buffer = try EditorDocumentBuffer(url: url, position: positions.position(for: url) ?? 0)
        status = EditorStatusController(buffer: buffer)
    }

    func renderDocument(store: DocumentStore, settings: AppSettings, explicit: Bool = true) {
        render.render(self, store: store, settings: settings,
                      fontSize: NSFont.preferredFont(forTextStyle: .body).pointSize, explicit: explicit)
    }

    func changed() {
        guard !closed else { return }
        autosave.schedule { [weak self] in self?.save() }
        if buffer.dirty { render.scheduleUpdate(self) }
    }

    @discardableResult
    func save() -> Bool {
        guard !closed else { return true }
        autosave.cancel()
        if cloudDisconnected && buffer.dirty {
            failure = "The iCloud account changed. Choose Save a Copy to save your edits on this Mac."
            return false
        }
        do {
            if buffer.dirty { refresh?.cancel() }
            try buffer.save()
            positions.save(position: buffer.position, for: url)
            return true
        } catch {
            failure = "Could not save \(url.libraryTitle). \(error.localizedDescription)" +
                (error is LibraryError ? "" : " Check available disk space and file permissions.")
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
    }
}

extension EditorSession {
    func checkForExternalChanges() {
        guard !reportedExternalChange, !cloudDisconnected else { return }
        refresh?.cancel()
        let file = url
        refresh = Task { [weak self] in
            let result = await Task.detached { Result { try CoordinatedFileAccess.read(file) } }.value
            guard !Task.isCancelled, let self, !closed, !cloudDisconnected, file == url,
                  failure == nil else { return }
            switch result {
            case .success(let data):
                guard buffer.differsFromSaved(data) else { return }
                reportedExternalChange = true
                failure = buffer.dirty ? LibraryError.changed.localizedDescription :
                    "This document changed in iCloud. Close and reopen it to read the latest version."
            case .failure(let error):
                failure = "Could not refresh \(file.libraryTitle). \(error.localizedDescription) Check iCloud Drive."
            }
        }
    }
}
