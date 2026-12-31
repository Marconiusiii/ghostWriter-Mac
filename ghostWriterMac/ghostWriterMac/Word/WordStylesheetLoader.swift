import Foundation

nonisolated enum WordStylesheetLoader {
	static let folderName = "Word Stylesheets"
	static func directory(in root: URL) -> URL { root.appendingPathComponent(folderName, isDirectory: true) }
	private static let markerName = ".large-print-installed"
	private static let pendingMarker = "." + markerName + ".icloud"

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
			let pendingStyle = name.hasPrefix(".") && name.lowercased().hasSuffix(".json.icloud")
			guard name == markerName || name == pendingMarker || pendingStyle || item.pathExtension.lowercased() == "json",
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
				throw WordThemeError.invalid(String(localized: "Word Stylesheets is already in use. Rename that item in the Library or choose Standard Word output."))
			}
		} else {
			try files.createDirectory(at: folder, withIntermediateDirectories: false)
		}
		return folder
	}

	static func loadSelection(_ filename: String, in root: URL) async throws -> WordExportTheme? {
		guard !filename.isEmpty else { return nil }
		try Task.checkCancellation()
		if let theme = BuiltInExportTheme.find(filename) { return try theme.wordStyle() }
		do {
			guard let theme = try await load(in: root, filename: filename) else {
				throw WordThemeError.invalid(String(localized: "The file is no longer available. Choose another stylesheet or Standard Word output."))
			}
			return theme
		} catch is CancellationError { throw CancellationError() }
		catch { throw WordThemeError.invalid(String(localized: "\(filename): \(error.localizedDescription)")) }
	}

	static let bundled = BuiltInExportTheme.allCases.map { Choice(filename: $0.id) }

	// An unchanged legacy example uses the bundled row. Never merge a modified file by name.
	static func combined(_ files: [Choice]) -> [Choice] {
		bundled + files.filter { !$0.originalSample }
	}

	static func selectionID(_ filename: String, in files: [Choice]) -> String {
		if filename == "Large Print.json", files.contains(where: { $0.originalSample }) {
			return BuiltInExportTheme.largePrint.id
		}
		return filename
	}

	struct Choice: Identifiable, Equatable, Sendable {
		var filename: String
		var error: String?
		var version: Version?
		var id: String { filename }
		var originalSample = false
		var builtIn: BuiltInExportTheme? { BuiltInExportTheme.find(filename) }
		var baseName: String { builtIn?.name ?? String(filename.dropLast(5)) }
		var name: String {
			if let builtIn { return builtIn.name }
			return BuiltInExportTheme.personalName(baseName)
		}
	}

	// Only a request to manage personal styles should create a Library folder.
	static func personalFolder(in root: URL) throws -> URL {
		let folder = try prepare(in: root)
		let marker = folder.appendingPathComponent(markerName)
		if !FileManager.default.fileExists(atPath: marker.path),
			!FileManager.default.fileExists(atPath: folder.appendingPathComponent(pendingMarker).path) {
			try Data().write(to: marker, options: .withoutOverwriting)
		}
		return folder
	}

	static func choices(in root: URL, installExample: Bool = true) async throws -> [Choice] {
		try Task.checkCancellation()
		if !installExample && !FileManager.default.fileExists(atPath: directory(in: root).path) { return [] }
		let folder = try prepare(in: root)
		let sample = folder.appendingPathComponent("Large Print.json")
		// Install the optional example once per library; respect subsequent deletion.
		let marker = folder.appendingPathComponent(markerName)
		if installExample, !FileManager.default.fileExists(atPath: marker.path),
			!FileManager.default.fileExists(atPath: folder.appendingPathComponent(pendingMarker).path) {
			if !FileManager.default.fileExists(atPath: sample.path),
				!FileManager.default.fileExists(atPath: folder.appendingPathComponent(".Large Print.json.icloud").path) {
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
				guard let style = try await load(in: root, filename: url.lastPathComponent, checkedFolder: true) else {
					throw WordThemeError.invalid(String(localized: "The stylesheet is no longer available."))
				}
				let original = url.lastPathComponent == sample.lastPathComponent && style == (try? BuiltInExportTheme.largePrint.wordStyle())
				result.append(Choice(filename: url.lastPathComponent, version: try Version(url), originalSample: original))
			} catch is CancellationError { throw CancellationError() }
			catch { result.append(Choice(filename: url.lastPathComponent, error: error.localizedDescription, version: try? Version(url))) }
		}
		return result
	}

	static let changed = Notification.Name("WordStylesheetsChanged")

	struct Version: Equatable, Sendable {
		let number: UInt64
		let modified: Date
		let size: UInt64

		init(_ url: URL) throws {
			let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
			guard attributes[.type] as? FileAttributeType == .typeRegular,
				let number = attributes[.systemFileNumber] as? NSNumber,
				let modified = attributes[.modificationDate] as? Date,
				let size = attributes[.size] as? NSNumber else {
				throw WordThemeError.invalid(String(localized: "Choose a regular Word stylesheet file."))
			}
			self.number = number.uint64Value
			self.modified = modified
			self.size = size.uint64Value
		}
	}

	static func filename(for input: String) throws -> String {
		var name = input.trimmingCharacters(in: .whitespacesAndNewlines)
		if name.lowercased().hasSuffix(".json") { name.removeLast(5) }
		name = name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains(":"),
			name.rangeOfCharacter(from: .controlCharacters) == nil, name.utf8.count <= 250,
			name.localizedCaseInsensitiveCompare("Standard Word output") != .orderedSame else {
			throw WordThemeError.invalid(String(localized: "Enter a different stylesheet name without slashes, colons or a leading period."))
		}
		return name + ".json"
	}

	private static func destination(_ name: String, in root: URL) throws -> URL {
		let filename = try filename(for: name)
		let folder = try personalFolder(in: root)
		let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
		guard !names.contains(where: {
			$0.caseInsensitiveCompare(filename) == .orderedSame ||
			$0.caseInsensitiveCompare(".\(filename).icloud") == .orderedSame
		}) else {
			throw WordThemeError.invalid(String(localized: "A stylesheet named “\(filename.dropLast(5))” already exists. Choose a different name."))
		}
		return folder.appendingPathComponent(filename)
	}

	private static func check(_ entry: Choice, at url: URL) throws {
		try DocumentAvailability.requireLocal(url)
		guard let version = entry.version, try Version(url) == version else {
			throw WordThemeError.invalid(String(localized: "The stylesheet changed. Select it again and retry."))
		}
	}

	static func file(_ entry: Choice, in root: URL) throws -> URL {
		let folder = directory(in: root)
		guard !entry.filename.hasPrefix("."), !entry.filename.contains("/"),
			entry.filename.lowercased().hasSuffix(".json"), managed(folder) else {
			throw WordThemeError.invalid(String(localized: "Choose a file in Word Stylesheets."))
		}
		let url = folder.appendingPathComponent(entry.filename)
		try check(entry, at: url)
		return url
	}

	@concurrent static func add(_ source: URL, in root: URL, name: String? = nil, original: Choice? = nil) async throws -> String {
		try Task.checkCancellation()
		let access = source.startAccessingSecurityScopedResource()
		defer { if access { source.stopAccessingSecurityScopedResource() } }
		guard source.pathExtension.lowercased() == "json" else {
			throw WordThemeError.invalid(String(localized: "Choose a Word stylesheet with a .json extension."))
		}
		var error: NSError?
		var result: Result<Data, Error>?
		NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &error) { url in
			result = Result {
				if let original { try check(original, at: url) }
				_ = try Version(url)
				let handle = try FileHandle(forReadingFrom: url)
				defer { try? handle.close() }
				let data = try handle.read(upToCount: WordExportTheme.maximumBytes + 1) ?? Data()
				_ = try WordExportTheme.decode(data)
				return data
			}
		}
		if let error { throw error }
		guard let result else { throw CocoaError(.fileReadUnknown) }
		let data = try result.get()
		try Task.checkCancellation()
		let target = try destination(name ?? source.lastPathComponent, in: root)
		try CoordinatedFileAccess.write(target) { url in
			try Task.checkCancellation()
			try data.write(to: url, options: .withoutOverwriting)
		}
		return target.lastPathComponent
	}

	@concurrent static func rename(_ entry: Choice, to name: String, in root: URL) async throws -> String {
		try Task.checkCancellation()
		let source = try file(entry, in: root)
		if try filename(for: name) == entry.filename { return entry.filename }
		let target = try destination(name, in: root)
		try CoordinatedFileAccess.move(source, to: target)
		return target.lastPathComponent
	}

	@concurrent static func delete(_ entry: Choice, in root: URL) async throws {
		try Task.checkCancellation()
		let url = try file(entry, in: root)
		try CoordinatedFileAccess.write(url, options: .forDeleting) { target in
			try Task.checkCancellation()
			try check(entry, at: target)
			try FileManager.default.removeItem(at: target)
		}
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
