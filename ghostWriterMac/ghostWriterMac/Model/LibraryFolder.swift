import Foundation

struct LibraryFolder: Identifiable, Hashable {
    let id: URL
    let children: [LibraryFolder]?
    var flattened: [URL] { [id] + (children ?? []).flatMap(\.flattened) }
}

enum Location: Hashable {
    case all, folder(URL), deleted
}
