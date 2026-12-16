import Foundation

nonisolated struct CustomStylesheet: Codable, Equatable, Sendable {
    private(set) var filename: String
    private var bookmark: Data

    enum Failure: LocalizedError {
        case unavailable(String), unreadable(String), linked(String)
        var errorDescription: String? {
            switch self {
            case .unavailable(let name):
                "Could not open \(name). Choose the stylesheet again or select another document style."
            case .unreadable(let name):
                "Could not read \(name). Choose a UTF-8 CSS file."
            case .linked(let name):
                "\(name) references other files. Choose a self-contained CSS file."
            }
        }
    }

    init(url: URL) throws {
        filename = url.lastPathComponent
        _ = try Self.contents(at: url)
        bookmark = try Self.bookmark(for: url)
    }

    private static func bookmark(for url: URL) throws -> Data {
        do {
            return try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                        includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch { throw Failure.unavailable(url.lastPathComponent) }
    }

    mutating func read() throws -> String {
        var stale = false
        let url: URL
        do {
            url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        } catch { throw Failure.unavailable(filename) }
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let css = try Self.contents(at: url)
        if stale { bookmark = try Self.bookmark(for: url) }
        filename = url.lastPathComponent
        return css
    }

    static func contents(at url: URL) throws -> String {
        let name = url.lastPathComponent
        guard url.isFileURL, url.pathExtension.lowercased() == "css" else { throw Failure.unreadable(name) }
        let data: Data
        do { data = try Data(contentsOf: url, options: .mappedIfSafe) }
        catch { throw Failure.unavailable(name) }
        guard var css = String(data: data, encoding: .utf8), !css.contains("\0"),
              css.range(of: "</style", options: .caseInsensitive) == nil else { throw Failure.unreadable(name) }
        if css.first == "\u{feff}" { css.removeFirst() }
        // Ignore commented imports. Embedded data and in-document fragments are self-contained.
        // Never translate a relative URL into a path on the author's Mac.
        let tokens = css.replacingOccurrences(
            of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
        if tokens.range(of: #"(?i)@import\b|\burl\s*\(\s*['"]?(?!['"\s]|data:|#|\))"#,
                        options: .regularExpression) != nil {
            throw Failure.linked(name)
        }
        return css
    }
}
