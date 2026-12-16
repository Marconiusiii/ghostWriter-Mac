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
    private let autosave = EditorSaveController()
    private(set) var folders: [LibraryFolder] = []
    private(set) var documents: [URL] = []
    private(set) var deleted: [URL] = []
    private(set) var location: Location = .all
    private(set) var buffer: EditorDocumentBuffer?
    var trashSelection: URL?
    var sheet: LibrarySheet?
    var permanentDeletion: URL?
    var failure: String? {
        didSet { if failure == nil { canSaveCopy = false } }
    }
    private(set) var canSaveCopy = false
    var search = ""
    var selected: URL? { buffer?.url }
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
                try open(url)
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

    @discardableResult
    private func perform(_ action: () throws -> Void) -> Bool {
        do { try action(); return true }
        catch {
            failure = error is LibraryError ? error.localizedDescription :
                "The Library operation failed. \(error.localizedDescription) Check the file and its permissions."
            return false
        }
    }

    func changed() {
        autosave.schedule { [weak self] in self?.save() }
    }

    @discardableResult
    func save() -> Bool {
        autosave.cancel()
        guard let buffer else { return true }
        do {
            try buffer.save()
            positions.save(position: buffer.position, for: buffer.url)
            return true
        } catch {
            canSaveCopy = true
            failure = "Could not save \(buffer.url.libraryTitle). \(error.localizedDescription)" +
                (error is LibraryError ? "" : " Check available disk space and file permissions.")
            return false
        }
    }

    func saveCopy() {
        guard let buffer, buffer.dirty else { return }
        autosave.cancel()
        let position = buffer.position
        perform {
            let copy = try storage.destination(buffer.url.libraryTitle + " copy", in: root,
                                               folder: false, unique: true)
            let text = buffer.readText?() ?? buffer.text
            try Data(text.utf8).write(to: copy, options: .withoutOverwriting)
            positions.save(position: position, for: copy)
            try reload()
            try reveal(copy)
            sheet = nil
            failure = nil
        }
    }

    private func open(_ url: URL?) throws {
        if let url {
            let next = try EditorDocumentBuffer(url: url, position: positions.position(for: url) ?? 0)
            buffer = next
        } else {
            buffer = nil
        }
        metadata.lastDocument = url
    }

    func select(_ url: URL?) {
        guard url != selected, url.map(documents.contains) ?? true, save() else { return }
        perform {
            if let url, location != .all, directory.path != url.deletingLastPathComponent().path {
                location = .folder(url.deletingLastPathComponent())
            }
            try open(url)
        }
    }

    func navigate(_ next: Location?) {
        guard let next, location != next, save() else { return }
        location = next
        search = ""
        if next == .deleted || !visible.contains(where: { $0 == selected }) {
            buffer = nil
            metadata.lastDocument = nil
        }
    }

    private func reveal(_ url: URL) throws {
        search = ""
        if url.hasDirectoryPath {
            location = .folder(url)
            try open(nil)
        } else {
            location = .folder(url.deletingLastPathComponent())
            try open(url)
        }
    }

    func create(_ name: String, parent: URL, folder: Bool) {
        guard save() else { return }
        perform {
            let url = try storage.create(name, in: parent, folder: folder)
            sheet = nil
            try reload()
            try reveal(url)
        }
    }

    func duplicate(_ url: URL) {
        guard save() else { return }
        perform {
            let target = try storage.destination(url.libraryTitle + " copy", in: url.deletingLastPathComponent(),
                                                 folder: url.hasDirectoryPath, unique: true)
            try FileManager.default.copyItem(at: url, to: target)
            try reload()
            try reveal(target)
        }
    }

    private func updatePaths(from old: URL, to target: URL) {
        positions.relocateTree(old, to: target)
        if let buffer, buffer.url.pathComponents.starts(with: old.pathComponents) {
            buffer.url = buffer.url.replacingAncestor(old, with: target)
            metadata.lastDocument = buffer.url
        }
        if case .folder(let folder) = location {
            location = .folder(folder.replacingAncestor(old, with: target))
        }
    }

    func relocate(_ url: URL, parent: URL, name: String) {
        guard save() else { return }
        perform {
            let target = try storage.relocate(url, to: parent, name: name)
            updatePaths(from: url, to: target)
            sheet = nil
            try reload()
            if !target.hasDirectoryPath {
                if location != .all { location = .folder(parent) }
                if selected != target { try open(target) }
            }
            search = ""
        }
    }

    func discard(_ url: URL) {
        guard save() else { return }
        perform {
            let target = try storage.discard(url)
            positions.relocateTree(url, to: target)
            if selected?.pathComponents.starts(with: url.pathComponents) == true { try open(nil) }
            if directory.pathComponents.starts(with: url.pathComponents) { location = .all }
            try reload()
        }
    }

    func restore(_ url: URL) {
        guard deleted.contains(url), save() else { return }
        perform {
            let target = try storage.restore(url, folders: directories)
            positions.relocateTree(url, to: target)
            try reload()
            try reveal(target)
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
