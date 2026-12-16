import Foundation

// Metadata includes documents whose contents haven't been downloaded yet.
@MainActor final class ICloudDocumentMonitor: NSObject {
    private let query = NSMetadataQuery()
    private var pending: Task<Void, Never>?
    private var root: URL?
    var onChange: (([URL: Document]) -> Void)?
    var onIdentityChange: (() -> Void)?

    func start(at root: URL) {
        stop()
        self.root = root
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(value: true)
        query.notificationBatchingInterval = 0.4
        query.operationQueue = .main
        for event in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            NotificationCenter.default.addObserver(self, selector: #selector(changed), name: event, object: query)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(accountChanged),
                                               name: .NSUbiquityIdentityDidChange, object: nil)
        if !query.start() { onIdentityChange?() }
    }

    func stop() {
        pending?.cancel()
        pending = nil
        NotificationCenter.default.removeObserver(self)
        if query.isStarted { query.stop() }
        root = nil
    }

    @objc nonisolated private func accountChanged() {
        Task { @MainActor [weak self] in self?.onIdentityChange?() }
    }

    @objc private func changed() {
        guard pending == nil else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard let self, let root else { return }
            pending = nil
            query.disableUpdates()
            var documents: [URL: Document] = [:]
            for index in 0..<query.resultCount {
                guard let item = query.result(at: index) as? NSMetadataItem,
                      let file = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { continue }
                let url = file.standardizedFileURL
                let relative = url.pathComponents.dropFirst(root.pathComponents.count)
                guard url.pathComponents.starts(with: root.pathComponents), !relative.isEmpty,
                      !relative.contains(where: { $0.hasPrefix(".") }),
                      ["md", "markdown"].contains(url.pathExtension.lowercased()) else { continue }
                let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
                func number(_ key: String) -> NSNumber? { item.value(forAttribute: key) as? NSNumber }
                let sync = DocumentSyncStatus.iCloudState(
                    downloadingStatus: status,
                    isDownloading: number(NSMetadataUbiquitousItemIsDownloadingKey)?.boolValue ?? false,
                    percentDownloaded: number(NSMetadataUbiquitousItemPercentDownloadedKey)?.doubleValue,
                    errorDescription: (item.value(forAttribute: NSMetadataUbiquitousItemDownloadingErrorKey) as? NSError)?.localizedDescription,
                    isUploaded: number(NSMetadataUbiquitousItemIsUploadedKey)?.boolValue,
                    isUploading: number(NSMetadataUbiquitousItemIsUploadingKey)?.boolValue ?? false,
                    percentUploaded: number(NSMetadataUbiquitousItemPercentUploadedKey)?.doubleValue,
                    uploadErrorDescription: (item.value(forAttribute: NSMetadataUbiquitousItemUploadingErrorKey) as? NSError)?.localizedDescription
                )
                documents[url] = Document(
                    url: url,
                    created: item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date,
                    modified: item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date,
                    byteCount: number(NSMetadataItemFSSizeKey)?.int64Value,
                    sync: sync,
                    remoteOnly: status == NSMetadataUbiquitousItemDownloadingStatusNotDownloaded
                )
            }
            query.enableUpdates()
            onChange?(documents)
        }
    }
}
