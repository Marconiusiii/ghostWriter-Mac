import AppKit

// Store inverse file operations, never copies of document contents. Redo uses
// the actual results of undo, including any unique names in Recently Deleted.
struct LibraryUndo {
	enum Action: String {
		case paste = "Paste", duplicate = "Duplicate", move = "Move", rename = "Rename"
		case trash = "Move to Trash", restore = "Restore"
	}

	struct Step {
		let source: URL
		let destination: URL?
		let original: URL?
		let trashIdentity: (any NSCopying & NSSecureCoding & NSObjectProtocol)?

		init(_ source: URL, to destination: URL? = nil, original: URL? = nil, trash: URL? = nil) {
			self.source = source
			self.destination = destination
			self.original = original
			if source.deletingLastPathComponent() == trash {
				trashIdentity = try? URL(fileURLWithPath: source.path)
					.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
			} else {
				trashIdentity = nil
			}
		}
	}

	struct Order {
		let folder: URL?
		let keys: [String]

		init(_ folder: URL?, in store: DocumentStore) {
			self.folder = folder
			keys = store.metadata.sort(for: folder).manualOrder
		}

		func apply(to store: DocumentStore) {
			var sort = store.metadata.sort(for: folder)
			sort.manualOrder = keys
			store.metadata.setSort(sort, for: folder)
		}
	}

	let action: Action
	var steps: [Step] = []
	var order: Order?
	var reordered: [URL] = []
}

extension DocumentStore {
	func handleLibraryUndo(_ event: NSEvent) -> Bool {
		let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
		guard flags == .command || flags == [.command, .shift],
			event.charactersIgnoringModifiers?.lowercased() == "z",
			let manager = libraryUndoManager, !working, !disconnected,
			sheet == nil, permanentDeletion == nil, documentDrag.source == nil else { return false }
		let redo = flags.contains(.shift)
		guard redo ? manager.canRedo : manager.canUndo else { return false }
		if !event.isARepeat {
			if redo { manager.redo() } else { manager.undo() }
		}
		return true
	}

	func registerLibraryUndo(_ change: LibraryUndo) {
		guard let manager = libraryUndoManager, manager.isUndoRegistrationEnabled,
			!change.steps.isEmpty || !change.reordered.isEmpty else { return }
		let group = !manager.groupsByEvent && manager.groupingLevel == 0
		if group { manager.beginUndoGrouping() }
		manager.registerUndo(withTarget: self) { store in
			store.replay(change)
		}
		manager.setActionName(NSLocalizedString(change.action.rawValue, comment: ""))
		if group { manager.endUndoGrouping() }
	}

	private func validate(_ step: LibraryUndo.Step) throws {
		let source = step.source
		let storage = try library(for: source)
		let parent = source.deletingLastPathComponent()
		let current = URL(fileURLWithPath: source.path)
		let info = try current.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .fileResourceIdentifierKey])
		guard info.isSymbolicLink == false, info.isDirectory == source.hasDirectoryPath,
			parent.resolvingSymlinksInPath().path == parent.standardizedFileURL.path else {
			throw LibraryError.invalidLocation
		}
		if parent == storage.trash {
			guard deleted.contains(source), step.trashIdentity?.isEqual(info.fileResourceIdentifier) == true else {
				throw LibraryError.invalidLocation
			}
		} else if !containsItem(source) { throw LibraryError.invalidLocation }
		guard let destination = step.destination else { return }
		let folder = destination.deletingLastPathComponent()
		guard folder == storage.trash || directories.contains(folder),
			folder.resolvingSymlinksInPath().path == folder.standardizedFileURL.path,
			try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
			throw LibraryError.invalidLocation
		}
		guard !FileManager.default.fileExists(atPath: destination.path),
			(try? FileManager.default.destinationOfSymbolicLink(atPath: destination.path)) == nil else {
			throw LibraryError.exists
		}
	}

	private func apply(_ step: LibraryUndo.Step) throws -> LibraryUndo.Step {
		let source = step.source
		let storage = try library(for: source)
		if let destination = step.destination, destination.deletingLastPathComponent() != storage.trash {
			if source.deletingLastPathComponent() == storage.trash {
				let original = storage.originalLocation(of: source)
				try restoreOnDisk(source, to: destination)
				return .init(destination, to: source, original: original)
			}
			let target = try relocateOnDisk(source, parent: destination.deletingLastPathComponent(),
				name: destination.libraryTitle)
			return .init(target, to: source)
		}
		let deleted = try discardOnDisk(source, to: step.destination, original: step.original)
		return .init(deleted, to: source, trash: storage.trash)
	}

	private func replay(_ change: LibraryUndo) {
		guard let manager = libraryUndoManager else { return }
		let undoing = manager.isUndoing
		let verb = undoing ? String(localized: "undo") : String(localized: "redo")
		var inverse = LibraryUndo(action: change.action, order: change.order.map { .init($0.folder, in: self) },
			reordered: change.reordered)
		do {
			guard !working, !disconnected, sheet == nil, permanentDeletion == nil,
				change.reordered.allSatisfy(containsItem) else { throw LibraryError.invalidLocation }
			for step in change.steps { try validate(step) }
			guard change.steps.allSatisfy({ flush($0.source) }) else { return }
			for step in change.steps {
				inverse.steps.append(try apply(step))
			}
			if !change.steps.isEmpty { try reload() }
		} catch {
			var reversed = true
			for step in inverse.steps.reversed() {
				do { _ = try apply(step) } catch { reversed = false }
			}
			if !inverse.steps.isEmpty { try? reload() }
			if !reversed {
				failure = String(localized: "Could not \(verb) all items. Check the Library and Deleted for the affected files.")
			} else if case LibraryError.exists = error {
				failure = String(localized: "Could not \(verb) \(NSLocalizedString(change.action.rawValue, comment: "")). Move or rename the item blocking the original location.")
			} else {
				failure = String(localized: "Could not \(verb) \(NSLocalizedString(change.action.rawValue, comment: "")). Check that the items and folders are available.")
			}
			return
		}

		change.order?.apply(to: self)
		inverse.steps.reverse()
		registerLibraryUndo(inverse)
		let results = inverse.steps.map(\.source) + change.reordered
		let visibleResults = results.filter(containsItem)
		if !visibleResults.isEmpty {
			let matching = visibleResults.filter { matches($0) }
			if !matching.isEmpty { setSelection(Set(matching)) }
		} else if location == .deleted {
			trashSelection = results.first
		}
		reportLibraryResult(undoing ? String(localized: "\(NSLocalizedString(change.action.rawValue, comment: "")) undone.") : String(localized: "\(NSLocalizedString(change.action.rawValue, comment: "")) redone."))
	}
}
