import Foundation

struct DocumentLibraryMetadataStore {
    let root: URL
    let defaults: UserDefaults
    private let lastKey = "lastLocalDocument"

    var lastDocument: URL? {
        get {
            guard let path = defaults.string(forKey: lastKey) else { return nil }
            return root.appendingPathComponent(path, isDirectory: false)
        }
        nonmutating set {
            defaults.set(newValue.map { DocumentStorageKey.key(for: $0, relativeTo: root) }, forKey: lastKey)
        }
    }
}
