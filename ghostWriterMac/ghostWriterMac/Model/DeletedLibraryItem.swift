import Foundation

struct DeletedItemRecord: Codable {
    let originalRelativePath: String

    static func file(for item: URL) -> URL {
        item.deletingLastPathComponent()
            .appendingPathComponent(".ghostwriter-\(item.lastPathComponent).json", isDirectory: false)
    }
}
