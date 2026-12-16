import Foundation

nonisolated struct DocumentMigration: Sendable {
    let source: URL
    let destination: URL
    let folderName: String

    struct Transfer: Sendable {
        let folder: URL
        let paths: [String]
    }

    enum Failure: LocalizedError {
        case overlapping, empty, invalid(String), verification(String)
        var errorDescription: String? {
            switch self {
            case .overlapping: "Choose a folder outside the destination Library."
            case .empty: "Choose a folder containing Markdown documents."
            case .invalid(let name): "Cannot copy \(name). Choose a folder without symbolic links or special files."
            case .verification(let name): "Could not verify the copy of \(name). Check the destination's available space."
            }
        }
    }

    // Publish one complete folder. A collision renames the entire folder so that
    // relative image references never point into a different document's assets.
    func copy() throws -> Transfer {
        let files = FileManager.default
        let from = source.resolvingSymlinksInPath().standardizedFileURL
        let to = destination.resolvingSymlinksInPath().standardizedFileURL
        guard !from.pathComponents.starts(with: to.pathComponents),
              !to.pathComponents.starts(with: from.pathComponents),
              !folderName.isEmpty, !folderName.hasPrefix("."), !folderName.contains("/")
        else { throw Failure.overlapping }
        let stage = to.appendingPathComponent(".ghostwriter-import-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        var published = false
        defer { if !published { try? files.removeItem(at: stage) } }
        var documents: [String] = []
        func visit(_ folder: URL, into output: URL, assets: Bool) throws {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .isPackageKey]
            for item in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) {
                try Task.checkCancellation()
                let name = item.lastPathComponent
                if folder == from && name == "Recently Deleted" { continue }
                let assetFolder = name.hasPrefix(".ghostwriter-assets-")
                if name.hasPrefix(".") && !assetFolder {
                    if name.hasSuffix(".icloud") {
                        let original = String(name.dropFirst().dropLast(7))
                        try files.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(original))
                        throw DocumentAvailability.downloading(original)
                    }
                    continue
                }
                let values = try item.resourceValues(forKeys: keys)
                guard values.isSymbolicLink != true else { throw Failure.invalid(name) }
                let directory = values.isDirectory == true
                let target = output.appendingPathComponent(name, isDirectory: directory)
                if directory {
                    if values.isPackage == true { continue }
                    try files.createDirectory(at: target, withIntermediateDirectories: false)
                    try visit(item, into: target, assets: assets || assetFolder)
                } else {
                    let ext = item.pathExtension.lowercased()
                    let markdown = ["md", "markdown"].contains(ext)
                    guard markdown || assets || ["jpg", "jpeg", "png", "gif", "webp", "svg", "heic", "avif"].contains(ext) else { continue }
                    guard values.isRegularFile == true else { throw Failure.invalid(name) }
                    let contents = try CoordinatedFileAccess.read(item)
                    try contents.write(to: target, options: .withoutOverwriting)
                    guard try Data(contentsOf: target) == contents else { throw Failure.verification(name) }
                    if markdown && !assets {
                        documents.append(DocumentStorageKey.key(for: item, relativeTo: from))
                    }
                }
            }
        }
        try visit(from, into: stage, assets: false)
        guard !documents.isEmpty else { throw Failure.empty }
        var count = 1
        var target = to.appendingPathComponent(folderName, isDirectory: true)
        while files.fileExists(atPath: target.path) {
            count += 1
            target = to.appendingPathComponent("\(folderName) \(count)", isDirectory: true)
        }
        try CoordinatedFileAccess.move(stage, to: target)
        published = true
        return Transfer(folder: target, paths: documents)
    }
}
