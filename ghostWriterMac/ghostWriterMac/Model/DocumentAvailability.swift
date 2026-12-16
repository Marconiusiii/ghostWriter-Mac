import Foundation

nonisolated enum DocumentAvailability: LocalizedError {
    case unavailable, downloading(String), conflict(String), signedOut, busy, saveFailed

    var errorDescription: String? {
        switch self {
        case .unavailable: "Could not open the ghostWriter iCloud folder. Check iCloud Drive access for ghostWriter."
        case .downloading(let name): "\(name) is downloading from iCloud. Open it again when the download finishes."
        case .conflict(let name): "\(name) has conflicting iCloud versions. Resolve the conflict before editing."
        case .signedOut: "Sign in to iCloud and enable iCloud Drive in System Settings."
        case .saveFailed: "Resolve the save error in the open document and switch again."
        case .busy: "Finish the open document dialogs before switching libraries."
        }
    }

    static func requireLocal(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey,
            .ubiquitousItemDownloadingErrorKey])
        guard values.isUbiquitousItem == true else { return }
        if values.ubiquitousItemHasUnresolvedConflicts == true { throw Self.conflict(url.lastPathComponent) }
        if values.ubiquitousItemDownloadingStatus == .notDownloaded {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
            if let error = values.ubiquitousItemDownloadingError { throw error }
            throw Self.downloading(url.lastPathComponent)
        }
    }
}
