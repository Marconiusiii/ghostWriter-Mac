import Foundation

nonisolated enum WordStylesheetLoader {
	static let folderName = "Word Stylesheets"
	static func directory(in root: URL) -> URL { root.appendingPathComponent(folderName, isDirectory: true) }
	private static let markerName = ".large-print-installed"

	// A folder name alone doesn't distinguish an existing Library folder.
	static func managed(_ folder: URL) -> Bool {
		guard folder.lastPathComponent == folderName,
			(try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
			let items = try? FileManager.default.contentsOfDirectory(at: folder,
				includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
		var recognized = false
		for item in items {
			let name = item.lastPathComponent
			if name == ".DS_Store" { continue }
			if name.hasPrefix(".") && name.lowercased().hasSuffix(".json.icloud") {
				recognized = true
				continue
			}
			guard name == markerName || item.pathExtension.lowercased() == "json",
				let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
				values.isRegularFile == true, values.isSymbolicLink != true else { return false }
			recognized = true
		}
		return recognized
	}

	static func prepare(in root: URL) throws -> URL {
		let folder = directory(in: root)
		let files = FileManager.default
		if files.fileExists(atPath: folder.path) {
			guard managed(folder) else {
				throw WordThemeError.invalid("Word Stylesheets is already in use. Rename that item in the Library or choose Standard Word output.")
			}
		} else {
			try files.createDirectory(at: folder, withIntermediateDirectories: false)
		}
		return folder
	}

	static func loadSelection(_ filename: String, in root: URL) async throws -> WordExportTheme? {
		guard !filename.isEmpty else { return nil }
		do {
			guard let theme = try await load(in: root, filename: filename) else {
				throw WordThemeError.invalid(String(localized: "The file is no longer available. Choose another stylesheet or Standard Word output."))
			}
			return theme
		} catch is CancellationError { throw CancellationError() }
		catch { throw WordThemeError.invalid(String(localized: "\(filename): \(error.localizedDescription)")) }
	}

	struct Choice: Identifiable, Equatable, Sendable {
		var filename: String
		var error: String?
		var id: String { filename }
		var name: String { filename == "Large Print.json" ? String(localized: "Large Print") : String(filename.dropLast(5)) }
	}

	static func choices(in root: URL) async throws -> [Choice] {
		let folder = try prepare(in: root)
		let sample = folder.appendingPathComponent("Large Print.json")
		// Install the optional example once per library; respect subsequent deletion.
		let marker = folder.appendingPathComponent(markerName)
		if !FileManager.default.fileExists(atPath: marker.path) {
			if !FileManager.default.fileExists(atPath: sample.path) {
				try Data(largePrint.utf8).write(to: sample, options: .withoutOverwriting)
			}
			try Data().write(to: marker, options: .withoutOverwriting)
		}
		let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
			.filter { $0.pathExtension.lowercased() == "json" }
			.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
		var result: [Choice] = []
		for url in urls {
			try Task.checkCancellation()
			do {
				guard try await load(in: root, filename: url.lastPathComponent, checkedFolder: true) != nil else {
					throw WordThemeError.invalid(String(localized: "The stylesheet is no longer available."))
				}
				result.append(Choice(filename: url.lastPathComponent))
			} catch is CancellationError { throw CancellationError() }
			catch { result.append(Choice(filename: url.lastPathComponent, error: error.localizedDescription)) }
		}
		return result
	}

	static let largePrint = """
	{
		"version": 1,
		"body": { "font": "Arial", "size": 18, "lineSpacing": 1.5, "spaceAfter": 12 },
		"headings": {
			"1": { "size": 28, "keepWithNext": true },
			"2": { "size": 24, "keepWithNext": true },
			"3": { "size": 22, "keepWithNext": true },
			"4": { "size": 20, "keepWithNext": true },
			"5": { "size": 18, "keepWithNext": true },
			"6": { "size": 18, "keepWithNext": true }
		}
	}
	"""

	private static func load(in root: URL, filename: String, checkedFolder: Bool = false) async throws -> WordExportTheme? {
		try Task.checkCancellation()
		guard filename == URL(fileURLWithPath: filename).lastPathComponent,
				filename.lowercased().hasSuffix(".json") else { throw WordThemeError.invalid(String(localized: "Choose a JSON file in Word Stylesheets.")) }
		let folder = directory(in: root)
		guard checkedFolder || managed(folder) else { return nil }
		let url = folder.appendingPathComponent(filename)
		guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else { return nil }
		let values: URLResourceValues
		do { values = try url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]) }
		catch let error as NSError where error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) { return nil }
		if values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus == .notDownloaded {
			try FileManager.default.startDownloadingUbiquitousItem(at: url)
			let deadline = Date().addingTimeInterval(30)
			while true {
				try Task.checkCancellation()
				var refreshedURL = url
				refreshedURL.removeAllCachedResourceValues()
				let status = try refreshedURL.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
				if status == .current || status == .downloaded { break }
				guard Date() < deadline else { throw WordThemeError.invalid(String(localized: "\(filename) is not downloaded yet. Try again when it is available in Finder.")) }
				try await Task.sleep(for: .milliseconds(250))
			}
		}
		try Task.checkCancellation()
		do { return try WordExportTheme.load(from: url) }
		catch let error as NSError where error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) { return nil }
	}
}
