import Foundation
import Observation

// Resolve the current URL at the time of the action. An open file or one
// of its parent folders may be moved while an editor sheet is visible.
enum EditorSheet: Identifiable {
    case document, newTab, rename, export
    var id: Self { self }
}

@MainActor @Observable final class EditorSession: Identifiable {
    let id = UUID()
    let buffer: EditorDocumentBuffer
    private let positions: EditorPositionStore
    private let autosave = EditorSaveController()
    private(set) var closed = false
    var sheet: EditorSheet?
    var failure: String?
    var pendingOpen: URL?
    var pendingMode: DocumentOpeningPreference?
    var url: URL { buffer.url }

    init(url: URL, positions: EditorPositionStore) throws {
        self.positions = positions
        buffer = try EditorDocumentBuffer(url: url, position: positions.position(for: url) ?? 0)
    }

    func changed() {
        guard !closed else { return }
        autosave.schedule { [weak self] in self?.save() }
    }

    @discardableResult
    func save() -> Bool {
        guard !closed else { return true }
        autosave.cancel()
        do {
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
        closed = true
        buffer.readText = nil
    }
}
