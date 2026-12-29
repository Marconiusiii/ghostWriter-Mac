import AppKit

@MainActor final class LibraryClipboard {
	private let board: NSPasteboard
	private let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

	init(board: NSPasteboard = .general) {
		self.board = board
	}

	var hasFiles: Bool {
		board.canReadObject(forClasses: [NSURL.self], options: options)
	}

	func copy(_ urls: [URL], from store: DocumentStore) {
		guard !urls.isEmpty, urls.allSatisfy(store.containsItem), urls.allSatisfy(store.flush) else { return }
		board.clearContents()
		if board.writeObjects(urls.map { $0 as NSURL }) {
			store.reportLibraryResult(urls.count == 1 ? "Copied \(urls[0].lastPathComponent)." : "Copied \(urls.count) items.")
		} else {
			store.failure = "Could not copy the selection. Select the items and copy again."
		}
	}

	@discardableResult
	func paste(in store: DocumentStore, moving: Bool, focusedRow: URL?, column: URL?) -> Bool {
		let parent = column ?? store.directory
		let row = focusedRow ?? store.selected
		if let row, row.hasDirectoryPath, row != parent {
			return paste(into: row, in: store, moving: moving, keepFolderVisible: true)
		}
		return paste(into: parent, in: store, moving: moving)
	}

	@discardableResult
	func paste(into folder: URL, in store: DocumentStore, moving: Bool, keepFolderVisible: Bool = false) -> Bool {
		guard let files = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
			!files.isEmpty else { return false }
		let scopes = files.filter { $0.startAccessingSecurityScopedResource() }
		defer { for url in scopes { url.stopAccessingSecurityScopedResource() } }
		let urls = files.map(DocumentStorageKey.normalized)
		guard !moving || urls.allSatisfy(store.containsItem) else {
			store.failure = "Move Here requires items from this Library. Use Paste to copy documents from Finder."
			return false
		}
		return store.transfer(urls, operation: moving ? .move(folder) : .paste(folder),
			keepFolderVisible: keepFolderVisible, fromClipboard: true)
	}
}

private enum ClipboardError: LocalizedError {
	case unsupported
	var errorDescription: String? { "Choose Markdown or plain text files to paste from Finder." }
}

enum LibraryOperation {
	case paste(URL), move(URL), duplicate, trash
}

extension DocumentStore {
	// A folder and its descendants can both be selected in a disclosed branch.
	// Resolve the top-level sources before touching any files.
	private func transferSources(_ urls: [URL]) -> [URL] {
		let folders = Set(urls.filter(\.hasDirectoryPath).map(\.path))
		var seen = Set<String>()
		return urls.filter { url in
			guard seen.insert(url.path).inserted else { return false }
			if folders.isEmpty { return true }
			var parent = url.deletingLastPathComponent()
			while parent.path != "/" {
				if folders.contains(parent.path) { return false }
				parent.deleteLastPathComponent()
			}
			return true
		}
	}

	private func validateTransfer(_ sources: [URL], operation: LibraryOperation) throws {
		var reserved = Set<String>()
		for source in sources {
			let internalItem = containsItem(source)
			let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey])
			guard values.isSymbolicLink != true, values.isDirectory == source.hasDirectoryPath else {
				throw LibraryError.invalidLocation
			}
			if !internalItem {
				guard case .paste = operation, !containsLibraryFile(source), values.isRegularFile == true,
					Document.isLibraryFile(source) else { throw ClipboardError.unsupported }
			}
			let destination: URL
			switch operation {
			case .move(let folder): destination = folder
			case .paste(let folder): destination = folder
			case .duplicate, .trash: continue
			}
			guard destination == root || (destination.hasDirectoryPath && containsItem(destination)),
				!destination.pathComponents.starts(with: source.pathComponents) else { throw LibraryError.invalidLocation }
			if case .move = operation {
				if destination.path == source.deletingLastPathComponent().path { continue }
				let target = try storage.destination(source.libraryTitle, in: destination,
					folder: source.hasDirectoryPath, preserving: source)
				guard reserved.insert(target.lastPathComponent.lowercased()).inserted else { throw LibraryError.exists }
			}
		}
	}

	@discardableResult
	func transfer(_ urls: [URL], operation: LibraryOperation, announced: Bool = false,
		keepFolderVisible: Bool = false, fromClipboard: Bool = false) -> Bool {
		guard !working, !disconnected, !urls.isEmpty else { return false }
		let sources = transferSources(urls)
		var results = [URL]()
		var undo: LibraryUndo
		switch operation {
		case .move(let folder): undo = LibraryUndo(action: .move, order: .init(folder, in: self))
		case .duplicate: undo = LibraryUndo(action: .duplicate)
		case .paste: undo = LibraryUndo(action: .paste)
		case .trash: undo = LibraryUndo(action: .trash)
		}
		// A partial transfer still needs a way to reverse its completed items.
		defer { registerLibraryUndo(undo) }
		var completed = 0
		do {
			try validateTransfer(sources, operation: operation)
			guard sources.allSatisfy(flush) else { return false }
			for source in sources {
				switch operation {
				case .trash:
					let target = try discardOnDisk(source)
					undo.steps.append(.init(target, to: source, trash: storage.trash))
				case .move(let folder):
					if source.deletingLastPathComponent().path == folder.path { continue }
					let target = try relocateOnDisk(source, parent: folder, name: source.libraryTitle)
					undo.steps.append(.init(target, to: source))
					results.append(target)
				case .duplicate, .paste:
					let parent: URL
					if case .paste(let folder) = operation { parent = folder }
					else { parent = source.deletingLastPathComponent() }
					let same = parent.path == source.deletingLastPathComponent().path
					let target = try storage.destination(source.libraryTitle + (same ? " copy" : ""),
						in: parent, folder: source.hasDirectoryPath, unique: true, preserving: source)
					if source.hasDirectoryPath {
						try FileManager.default.copyItem(at: source, to: target)
					} else if containsItem(source) {
						try DocumentAssets.duplicate(source, to: target)
					} else {
						try CoordinatedFileAccess.write(target) { try FileManager.default.copyItem(at: source, to: $0) }
					}
					if containsItem(source) { metadata.relocateTree(source, to: target, copying: true) }
					undo.steps.append(.init(target))
					results.append(target)
				}
				completed += 1
			}
		} catch {
			let reason = error is LibraryError || error is DocumentAssets.Failure || error is ClipboardError
				? error.localizedDescription : "The operation failed. Check the file names and access permissions."
			failure = completed == 0 ? reason : "Completed \(completed) of \(sources.count) items. \(reason)"
			if completed > 0 {
				do { try reload() }
				catch { failure = "Completed \(completed) of \(sources.count) items. Reopen the Library to refresh the list." }
			}
			return false
		}
		guard completed > 0 else { return false }
		do { try reload() }
		catch {
			failure = "The files changed, but the Library could not refresh. Reopen the Library."
			return false
		}
		let fromSheet = sheet != nil
		if case .move = sheet { sheet = nil }
		var message: String?
		switch operation {
		case .trash:
			reportLibraryResult(completed == 1 ? "Moved to Trash." : "Moved \(completed) items to Trash.")
			return true
		case .duplicate:
			message = completed == 1 ? "Duplicated \(sources[0].lastPathComponent)." : "Duplicated \(completed) items."
		case .paste(let folder), .move(let folder):
			if !keepFolderVisible { navigate(.folder(folder)) }
			if case .move = operation {
				var order = metadata.sort(for: folder)
				if order.field == .manual {
					let moved = Set(results)
					order.manualOrder = (children(in: folder).filter { !moved.contains($0) } + results).map(metadata.key)
					metadata.setSort(order, for: folder)
				}
				if !announced {
					if completed == 1 || !fromClipboard {
						message = DocumentPlacement.folder(folder).message(root: root, library: storage.name)
					} else {
						let name = folder == root ? storage.name : folder.lastPathComponent
						message = "Moved \(completed) items into \(name)."
					}
				}
			} else {
				message = completed == 1 ? "Pasted item." : "Pasted \(completed) items."
			}
			transferCompleted()
		}
		if !keepFolderVisible {
			if !search.isEmpty { search = "" }
			setSelection(Set(results))
		}
		if let message { reportLibraryResult(message, afterSheet: fromSheet) }
		return true
	}
}
