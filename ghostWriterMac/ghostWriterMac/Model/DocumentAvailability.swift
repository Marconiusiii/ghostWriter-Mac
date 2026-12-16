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

nonisolated enum DocumentSyncStatus: Equatable, Hashable, Sendable {
    case available
    case waitingToUpload
    case uploading(percent: Int?)
    case uploadFailed(String)
    case waitingForICloud
    case downloading(percent: Int?)
    case updating
    case failed(String)

    var statusDescription: String? {
        switch self {
        case .available:
            return nil
        case .waitingToUpload:
            return String(localized: "Waiting to Upload")
        case .uploading(let percent):
            if let percent {
                return String(localized: "Uploading to iCloud, \(percent) percent")
            }
            return String(localized: "Uploading to iCloud")
        case .uploadFailed(let message):
            return String(localized: "Upload failed. \(message)")
        case .waitingForICloud:
            return String(localized: "Waiting for iCloud")
        case .downloading(let percent):
            if let percent {
                return String(localized: "Downloading, \(percent) percent")
            }
            return String(localized: "Downloading")
        case .updating:
            return String(localized: "Updating from iCloud")
        case .failed:
            return String(localized: "Download failed")
        }
    }

    static func iCloudState(
        downloadingStatus: String?,
        isDownloading: Bool,
        percentDownloaded: Double?,
        errorDescription: String?,
        isUploaded: Bool? = nil,
        isUploading: Bool = false,
        percentUploaded: Double? = nil,
        uploadErrorDescription: String? = nil
    ) -> DocumentSyncStatus {
        if let uploadErrorDescription {
            return .uploadFailed(uploadErrorDescription)
        }

        if isUploading {
            return .uploading(
                percent: normalizedPercent(percentUploaded)
            )
        }

        if isUploaded == false {
            return .waitingToUpload
        }

        if let errorDescription {
            return .failed(errorDescription)
        }

        if isDownloading {
            return .downloading(
                percent: normalizedPercent(percentDownloaded)
            )
        }

        switch downloadingStatus {
        case URLUbiquitousItemDownloadingStatus.current.rawValue:
            return .available
        case URLUbiquitousItemDownloadingStatus.downloaded.rawValue:
            return .updating
        case URLUbiquitousItemDownloadingStatus.notDownloaded.rawValue:
            return .waitingForICloud
        default:
            // iCloud metadata arrives incrementally. Only an explicit
            // not-downloaded status proves that contents are remote.
            return .available
        }
    }

    private static func normalizedPercent(_ value: Double?) -> Int? {
        value.map {
            min(100, max(0, Int($0.rounded())))
        }
    }
}
