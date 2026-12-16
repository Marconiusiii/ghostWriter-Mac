import Foundation

struct Document: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    var title: String { url.deletingPathExtension().lastPathComponent }
}

extension URL {
    var libraryTitle: String {
        hasDirectoryPath ? lastPathComponent : Document(url: self).title
    }

    func replacingAncestor(_ old: URL, with new: URL) -> URL {
        guard pathComponents.starts(with: old.pathComponents) else { return self }
        let tail = pathComponents.dropFirst(old.pathComponents.count)
        return tail.isEmpty ? new : new.appendingPathComponent(tail.joined(separator: "/"), isDirectory: hasDirectoryPath)
    }
}
