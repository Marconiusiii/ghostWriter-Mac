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
			case .overlapping: String(localized: "Choose a folder outside the destination Library.")
			case .empty: String(localized: "Choose a folder containing Markdown documents.")
			case .invalid(let name): String(localized: "Cannot copy \(name). Choose a folder without symbolic links or special files.")
			case .verification(let name): String(localized: "Could not verify the copy of \(name). Check the destination's available space.")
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
		var styles: URL?
		var presentations = [PresentationStyleFile]()
		var css = [PortableStylesheet]()
		func visit(_ folder: URL, into output: URL, assets: Bool) throws {
			let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .isPackageKey]
			for item in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) {
				try Task.checkCancellation()
				let name = item.lastPathComponent
				if folder == from && name == "Recently Deleted" { continue }
				let assetFolder = name.hasPrefix(".ghostwriter-assets-") || DocumentAssetNaming.managed(item)
				if name.hasPrefix(".") && !assetFolder && !(assets && name == DocumentAssetNaming.marker) {
					if name.hasSuffix(".icloud") {
						let original = String(name.dropFirst().dropLast(7))
						try files.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(original))
						throw DocumentAvailability.downloading(original)
					}
					continue
				}
				let values = try item.resourceValues(forKeys: keys)
				guard values.isSymbolicLink != true else { throw Failure.invalid(name) }
				if folder == from, StylesheetStorage.managed(item) {
					let snapshot = try StylesheetStorage(root: from).load()
					if let problem = snapshot.problem { throw problem }
					css = snapshot.entries
					continue
				}
				if folder == from, PresentationStyleStorage.managed(item) {
					let snapshot = try PresentationStyleStorage(root: from).load()
					guard snapshot.problem == nil else { throw PresentationStyleStorage.Failure.unavailable }
					presentations = snapshot.entries
					continue
				}
				if folder == from, WordStylesheetLoader.managed(item) {
					styles = item
					continue
				}
				let directory = values.isDirectory == true
				let target = output.appendingPathComponent(name, isDirectory: directory)
				if directory {
					if values.isPackage == true { continue }
					try files.createDirectory(at: target, withIntermediateDirectories: false)
					try visit(item, into: target, assets: assets || assetFolder)
				} else {
					let ext = item.pathExtension.lowercased()
					let markdown = Document.isLibraryFile(item)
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
		guard !documents.isEmpty || !presentations.isEmpty || !css.isEmpty else { throw Failure.empty }
		if !css.isEmpty { try StylesheetStorage(root: to).merge(css) }
		if !presentations.isEmpty { try PresentationStyleStorage(root: to).merge(presentations) }
		if documents.isEmpty { return Transfer(folder: to, paths: []) }
		var count = 1
		var target = to.appendingPathComponent(folderName, isDirectory: true)
		while files.fileExists(atPath: target.path) {
			count += 1
			target = to.appendingPathComponent("\(folderName) \(count)", isDirectory: true)
		}
		if let styles { try copyStylesheets(styles, to: to) }
		try CoordinatedFileAccess.move(stage, to: target)
		published = true
		return Transfer(folder: target, paths: documents)
	}

	private func copyStylesheets(_ source: URL, to root: URL) throws {
		let files = FileManager.default
		let inputs = try files.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
		var output: URL?
		for file in inputs {
			try Task.checkCancellation()
			let name = file.lastPathComponent
			if name.hasPrefix("."), name.hasSuffix(".icloud") {
				let original = String(name.dropFirst().dropLast(7))
				try files.startDownloadingUbiquitousItem(at: source.appendingPathComponent(original))
				throw DocumentAvailability.downloading(original)
			}
			guard file.pathExtension.lowercased() == "json" || name == ".large-print-installed" else { continue }
			guard try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { throw Failure.invalid(name) }
			let data = try CoordinatedFileAccess.read(file)
			if output == nil { output = try WordStylesheetLoader.prepare(in: root) }
			guard let output else { throw Failure.invalid(name) }
			var target = output.appendingPathComponent(name)
			var number = 1
			while files.fileExists(atPath: target.path) {
				if name.hasPrefix(".") || (try? CoordinatedFileAccess.read(target)) == data { break }
				number += 1
				target = output.appendingPathComponent("\(file.deletingPathExtension().lastPathComponent) \(number).json")
			}
			if files.fileExists(atPath: target.path) { continue }
			try data.write(to: target, options: .withoutOverwriting)
			guard try Data(contentsOf: target) == data else { throw Failure.verification(name) }
		}
	}
}
