import Foundation

nonisolated enum BoundedFile {
    static func read(_ url: URL, maximumBytes: Int) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize,
              size >= 0, size <= maximumBytes else {
            throw CocoaError(.fileReadTooLarge)
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while true {
            try Task.checkCancellation()
            let chunk = try handle.read(upToCount: min(65_536, maximumBytes - data.count + 1)) ?? Data()
            if chunk.isEmpty { return data }
            guard chunk.count <= maximumBytes - data.count else { throw CocoaError(.fileReadTooLarge) }
            data.append(chunk)
        }
    }

    static func containedURL(_ path: String, in directory: URL) -> URL? {
        guard let decoded = path.removingPercentEncoding, !decoded.hasPrefix("/"),
              !decoded.contains("\\"), URL(string: decoded)?.scheme == nil,
              !decoded.unicodeScalars.contains(where: { $0.value < 32 }) else { return nil }
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        let url = root.appendingPathComponent(decoded).standardizedFileURL.resolvingSymlinksInPath()
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        return url.path.hasPrefix(prefix) ? url : nil
    }
}
