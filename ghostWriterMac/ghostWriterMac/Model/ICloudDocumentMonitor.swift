import Foundation

// Metadata includes documents whose contents haven't been downloaded yet.
@MainActor final class ICloudDocumentMonitor: NSObject {
	private let query = NSMetadataQuery()
	private var pending: Task<Void, Never>?
	private var root: URL?
	private var otherPaths: Set<URL>?
	var onChange: (([URL: Document], Bool) -> Void)?
	var onStyleChange: (() -> Void)?
	var onStylesheetChange: (() -> Void)?
	private var stylesheets: [URL: String] = [:]
	private var styles: [URL: String] = [:]
	var onIdentityChange: (() async -> Void)?

	func start(at root: URL, startQuery: (NSMetadataQuery) -> Bool) -> Bool {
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
		return startQuery(query)
	}

	func stop() {
		pending?.cancel()
		pending = nil
		NotificationCenter.default.removeObserver(self)
		if query.isStarted { query.stop() }
		onIdentityChange = nil
		root = nil
		otherPaths = nil
		styles = [:]
		stylesheets = [:]
	}

	@objc nonisolated private func accountChanged() {
		Task { @MainActor [weak self] in await self?.onIdentityChange?() }
	}

	// The first style can arrive after its empty folder. Track membership
	// separately from style contents so edits don't rebuild the Library.
	func updateStructure(other: Set<URL>, css: Dictionary<URL, String>.Keys,
							presentations: Dictionary<URL, String>.Keys) -> Bool {
		var paths = other
		paths.formUnion(css)
		paths.formUnion(presentations)
		guard paths != otherPaths else { return false }
		otherPaths = paths
		return true
	}

	@objc private func changed() {
		guard pending == nil else { return }
		pending = Task { [weak self] in
			do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
			guard let self, let root else { return }
			pending = nil
			query.disableUpdates()
			var documents: [URL: Document] = [:]
			var other = Set<URL>()
			var currentStyles = [URL: String]()
			var currentCSS = [URL: String]()
			let rootComponents = root.pathComponents
			for index in 0..<query.resultCount {
				guard let item = query.result(at: index) as? NSMetadataItem,
						let file = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { continue }
				let url = DocumentStorageKey.normalized(file)
				let components = url.pathComponents
				let relative = components.dropFirst(rootComponents.count)
				guard components.starts(with: rootComponents), !relative.isEmpty else { continue }
				let css = relative.count == 2 && relative.first == StylesheetStorage.folderName &&
					StylesheetStorage.isStorageItem(url.lastPathComponent)
				if css || (relative.first == PresentationStyleStorage.folderName && url.pathExtension == "json") {
					let date = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
					let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
					let state = "\(date?.timeIntervalSince1970 ?? 0)-\(status ?? "")"
					if css {
						let conflict = item.value(forAttribute: NSMetadataUbiquitousItemHasUnresolvedConflictsKey) as? NSNumber
						currentCSS[url] = "\(state)-\(conflict?.boolValue ?? false)"
					} else {
						currentStyles[url] = state
					}
					continue
				}
				guard !relative.contains(where: { $0.hasPrefix(".") }), Document.isLibraryFile(url) else {
					// Empty folders and companion image inventories can change
					// which folders belong in the sidebar without changing a file.
					other.insert(url)
					continue
				}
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
			if currentCSS != stylesheets {
				stylesheets = currentCSS
				onStylesheetChange?()
			}
			if currentStyles != styles {
				styles = currentStyles
				onStyleChange?()
			}
			let structureChanged = updateStructure(other: other, css: currentCSS.keys, presentations: currentStyles.keys)
			onChange?(documents, structureChanged)
		}
	}
}
