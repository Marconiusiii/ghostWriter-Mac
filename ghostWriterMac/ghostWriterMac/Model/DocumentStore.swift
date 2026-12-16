import Foundation
import Observation

enum LibrarySheet: Identifiable {
    case document(URL), folder(URL), rename(URL), move(URL), export(URL)
    var id: String { String(describing: self) }
}

@MainActor @Observable final class DocumentStore {
    let storage: DocumentStorage
    private let metadata: DocumentLibraryMetadataStore
    private let positions: EditorPositionStore
    private(set) var sessions: [EditorSession] = []
    @ObservationIgnored var presentEditor: ((EditorSession, DocumentOpeningPreference?) -> Void)?
    @ObservationIgnored var dismissEditor: ((EditorSession) -> Void)?
    @ObservationIgnored var updateTitle: ((EditorSession) -> Void)?
    private var pendingOpen: URL?
    private(set) var folders: [LibraryFolder] = []
    private(set) var documents: [URL] = []
    private(set) var deleted: [URL] = []
    private(set) var location: Location = .all
    var trashSelection: URL?
    var sheet: LibrarySheet?
    var permanentDeletion: URL?
    var failure: String?
    var search = "" {
        didSet {
            if let selected, !visible.contains(selected) { select(nil) }
        }
    }
    private(set) var selected: URL?
    var root: URL { storage.root }
    var directories: [URL] { [root] + folders.flatMap(\.flattened) }

    var directory: URL {
        if case let .folder(url) = location { return url }
        return root
    }

    var visible: [URL] {
        documents.filter { url in
            (location == .all || url.deletingLastPathComponent().path == directory.path) &&
                (search.isEmpty || url.libraryTitle.localizedStandardContains(search))
        }
    }

    convenience init() { self.init(storage: .local) }

    init(storage: DocumentStorage, defaults: UserDefaults = .standard) {
        self.storage = storage
        metadata = DocumentLibraryMetadataStore(root: storage.root, defaults: defaults)
        positions = EditorPositionStore(defaults: defaults)
        positions.useLibraryRoot(storage.root)
        perform {
            try storage.prepare()
            try reload()
            if let last = metadata.lastDocument, let url = documents.first(where: { $0.path == last.path }) {
                select(url)
            }
        }
    }

    private func reload() throws {
        var urls: [URL] = []
        let tree = try storage.scan(root, documents: &urls)
        let trash = try storage.items(in: storage.trash)
        folders = tree
        documents = urls.sorted { $0.libraryTitle.localizedStandardCompare($1.libraryTitle) == .orderedAscending }
        deleted = trash
        if let trashSelection, !trash.contains(trashSelection) { self.trashSelection = nil }
    }

    private func perform(from owner: EditorSession? = nil, _ action: () throws -> Void) {
        do { try action() }
        catch {
            let message = error is LibraryError ? error.localizedDescription :
                "The Library operation failed. \(error.localizedDescription) Check the file and its permissions."
            if let owner { owner.failure = message } else { failure = message }
        }
    }

    func session(for url: URL) -> EditorSession? {
        sessions.first { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }
    }

    @discardableResult
    func open(_ url: URL, in mode: DocumentOpeningPreference? = nil,
              from owner: EditorSession? = nil) -> EditorSession? {
        if let existing = session(for: url) {
            presentEditor?(existing, mode)
            return existing
        }
        let path = url.standardizedFileURL.path
        guard let document = documents.first(where: { $0.path == path }) else {
            return nil
        }
        do {
            let session = try EditorSession(url: document, positions: positions)
            sessions.append(session)
            presentEditor?(session, mode)
            return session
        } catch {
            let message = "Could not open \(url.libraryTitle). \(error.localizedDescription) Check the file's permissions and UTF-8 encoding."
            if let owner { owner.failure = message } else { failure = message }
            return nil
        }
    }

    func sheetDismissed(from owner: EditorSession? = nil) {
        let url: URL?
        if let owner {
            url = owner.pendingOpen
            owner.pendingOpen = nil
        } else {
            url = pendingOpen
            pendingOpen = nil
        }
        if let url { open(url, in: owner?.pendingMode, from: owner) }
        owner?.pendingMode = nil
    }

    func finish(_ session: EditorSession) {
        session.finish()
        sessions.removeAll { $0 === session }
    }

    func saveAll() -> Bool {
        var firstFailure: EditorSession?
        for session in sessions where !session.save() {
            if firstFailure == nil { firstFailure = session }
        }
        if let firstFailure { presentEditor?(firstFailure, nil) }
        return firstFailure == nil
    }

    // Only flush documents affected by this particular file operation.
    func flush(_ url: URL) -> Bool {
        for session in sessions where session.url.pathComponents.starts(with: url.pathComponents) {
            if !session.save() {
                presentEditor?(session, nil)
                return false
            }
        }
        return true
    }

    func saveCopy(_ session: EditorSession) {
        let buffer = session.buffer
        guard !session.closed, buffer.dirty else { return }
        perform(from: session) {
            let copy = try storage.destination(session.url.libraryTitle + " copy", in: root,
                                               folder: false, unique: true)
            try buffer.writeCopy(to: copy)
            session.save()
            updateTitle?(session)
            session.failure = nil
            session.sheet = nil
            try reload()
        }
    }

    func select(_ url: URL?) {
        guard url != selected, url.map(visible.contains) ?? true else { return }
        selected = url
        metadata.lastDocument = url
    }

    func navigate(_ next: Location?) {
        guard let next, location != next else { return }
        location = next
        search = ""
        if next == .deleted { select(nil) }
    }

    private func reveal(_ url: URL) {
        search = ""
        if url.hasDirectoryPath {
            location = .folder(url)
            select(nil)
        } else {
            if location != .all { location = .folder(url.deletingLastPathComponent()) }
            select(url)
        }
    }

    func create(_ name: String, parent: URL, folder: Bool, from owner: EditorSession? = nil) {
        perform(from: owner) {
            let url = try storage.create(name, in: parent, folder: folder)
            try reload()
            if let owner {
                if case .newTab = owner.sheet { owner.pendingMode = .tabs }
                owner.pendingOpen = url
                owner.sheet = nil
            } else {
                reveal(url)
                if !folder { pendingOpen = url }
                sheet = nil
            }
        }
    }

    func duplicate(_ url: URL, from owner: EditorSession? = nil) {
        guard flush(url) else { return }
        perform(from: owner) {
            let target = try storage.destination(url.libraryTitle + " copy", in: url.deletingLastPathComponent(),
                                                 folder: url.hasDirectoryPath, unique: true)
            try FileManager.default.copyItem(at: url, to: target)
            try reload()
            if let owner { open(target, from: owner) } else { reveal(target) }
        }
    }

    func relocate(_ url: URL, parent: URL, name: String, from owner: EditorSession? = nil) {
        guard flush(url) else { return }
        perform(from: owner) {
            let target = try storage.relocate(url, to: parent, name: name)
            positions.relocateTree(url, to: target)
            for session in sessions where session.url.pathComponents.starts(with: url.pathComponents) {
                session.buffer.url = session.url.replacingAncestor(url, with: target)
                updateTitle?(session)
            }
            if case .folder(let folder) = location {
                location = .folder(folder.replacingAncestor(url, with: target))
            }
            let next = selected?.replacingAncestor(url, with: target)
            if let owner { owner.sheet = nil } else { sheet = nil }
            try reload()
            if owner == nil, !target.hasDirectoryPath {
                reveal(target)
            } else {
                select(next.flatMap { visible.contains($0) ? $0 : nil })
            }
        }
    }

    func discard(_ url: URL) {
        guard flush(url) else { return }
        perform {
            let target = try storage.discard(url)
            for session in sessions.filter({ $0.url.pathComponents.starts(with: url.pathComponents) }) {
                finish(session)
                dismissEditor?(session)
            }
            positions.relocateTree(url, to: target)
            if selected?.pathComponents.starts(with: url.pathComponents) == true { select(nil) }
            if directory.pathComponents.starts(with: url.pathComponents) { location = .all }
            try reload()
        }
    }

    func restore(_ url: URL) {
        guard deleted.contains(url) else { return }
        perform {
            let target = try storage.restore(url, folders: directories)
            positions.relocateTree(url, to: target)
            try reload()
            reveal(target)
        }
    }

    func purge(_ url: URL) {
        guard deleted.contains(url) else { return }
        perform {
            try storage.purge(url)
            positions.relocateTree(url, to: nil)
            try reload()
        }
    }
}
