import Foundation

// The local sandbox has a single writer. Check the on-disk version inside
// the coordinator's write window before replacing a user's document.
enum CoordinatedFileAccess {
    static func save(_ text: String, replacing original: Data, at url: URL) throws -> Data {
        let data = Data(text.utf8)
        var error: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) { target in
            result = Result {
                guard try Data(contentsOf: target) == original else {
                    throw LibraryError.changed
                }
                try data.write(to: target, options: .atomic)
            }
        }
        if let error { throw error }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        try result.get()
        return data
    }
}
