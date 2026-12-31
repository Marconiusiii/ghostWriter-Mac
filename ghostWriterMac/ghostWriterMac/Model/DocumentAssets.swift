import Foundation

// The same relative attachment convention is used by ghostWriter on iOS.
nonisolated enum DocumentAssets {
	static let prefix = ".ghostwriter-assets-"
	static func newName() -> String { prefix + UUID().uuidString.lowercased() }

	typealias Image = ExportImageResource.Resolved
	typealias Images = [String: Image]
	// A one-operation selection for external documents. Never persist these permissions.
	@TaskLocal static var selected: Images = [:]

	struct Edit: Sendable {
		let range: NSRange
		let value: String
	}

	struct Plan: Sendable {
		let original: String
		private(set) var edits: [Edit]
		private(set) var directory: String
		let files: [String: Data]

		init(_ text: String, images: Images) throws {
			original = text
			directory = newName()
			var names = [String: String]()
			var contents = [String: Data]()
			var changes = [Edit]()
			if !images.isEmpty {
				for (range, source) in try destinations(text) {
					guard let image = images[source] else { continue }
					if names[source] == nil {
						let name = DocumentAssetNaming.filename(image.fileName, used: Set(contents.keys))
						names[source] = name
						contents[name] = image.data
					}
					if let name = names[source] { changes.append(Edit(range: range, value: directory + "/" + name)) }
				}
				guard names.count == images.count else { throw Failure.syntax }
			}
			edits = changes
			files = contents
		}

		func named(for document: URL) -> Plan {
			guard !files.isEmpty else { return self }
			var plan = self
			plan.directory = DocumentAssetNaming.available(for: document)
			plan.edits = edits.map { Edit(range: $0.range, value: plan.directory + $0.value.dropFirst(directory.count)) }
			return plan
		}

		init(original: String, changes: [Edit]) {
			self.original = original
			edits = changes
			directory = ""
			files = [:]
		}

		var text: String {
			guard !edits.isEmpty else { return original }
			let result = NSMutableString(string: original)
			for edit in edits.reversed() { result.replaceCharacters(in: edit.range, with: edit.value) }
			return result as String
		}

		func selection(_ range: NSRange) -> NSRange {
			func offset(_ position: Int) -> Int {
				var result = position
				for edit in edits where edit.range.location < position {
					result += edit.value.utf16.count - min(edit.range.length, position - edit.range.location)
				}
				return result
			}
			let start = offset(range.location)
			return NSRange(location: start, length: offset(NSMaxRange(range)) - start)
		}

		func install(beside target: URL, commit: (String) throws -> Void) throws {
			guard !files.isEmpty else { return try commit(original) }
			let folder = target.deletingLastPathComponent().appendingPathComponent(directory, isDirectory: true)
			try CoordinatedFileAccess.write(folder) { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: false) }
			do {
				for (name, data) in files {
					try Task.checkCancellation()
					try CoordinatedFileAccess.write(folder.appendingPathComponent(name)) {
						try data.write(to: $0, options: .withoutOverwriting)
					}
				}
				let record = try DocumentAssetNaming.record(Array(files.keys))
				try record.write(to: folder.appendingPathComponent(DocumentAssetNaming.marker), options: .withoutOverwriting)
				try commit(text)
			} catch {
				try? remove(folder)
				throw error
			}
		}
	}

	enum Failure: LocalizedError {
		case syntax, changed, unsafe
		var errorDescription: String? {
			switch self {
			case .syntax: String(localized: "Could not update an image reference. Check its Markdown or HTML and try again.")
			case .changed: String(localized: "The document changed. Try again with the current document.")
			case .unsafe: String(localized: "Could not transfer the images. Check the attachment folder and try again.")
			}
		}
	}

	static func sources(_ text: String) -> [String] {
		AuthoredHTML.$resolvingResources.withValue(true) {
			MarkdownDocumentParser.parse(text.replacingOccurrences(of: "\r\n", with: "\n"), preservingHTML: true).images.map(\.source)
		}
	}

	// The parser identifies actual images but doesn't retain source offsets. Tag candidate
	// destinations in a scratch string and parse it again. Code, comments, unused definitions
	// and ordinary links never produce an image token and are left byte-for-byte intact.
	private static func destinations(_ text: String) throws -> [(NSRange, String)] {
		let pattern = #"(?im)!\[(?:\\.|[^\]\\]|\[[^\]]*\])*\]\(<?([^\s)>]+)>?|^[ \t]*\[[^\]\r\n]+\]:[ \t]*(\S+)|<img\b(?:[^>"']|"[^"]*"|'[^']*')*?\s+src\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))"#
		let regex = try NSRegularExpression(pattern: pattern)
		let tagged = NSMutableString(string: text)
		let token = "gw" + UUID().uuidString.lowercased()
		var ranges = [String: NSRange]()
		for match in regex.matches(in: text, range: NSRange(location: 0, length: tagged.length)).reversed() {
			guard let range = (1..<match.numberOfRanges).map({ match.range(at: $0) }).first(where: { $0.location != NSNotFound }) else { continue }
			let key = token + String(ranges.count)
			ranges[key] = range
			tagged.replaceCharacters(in: range, with: key)
		}
		let original = sources(text)
		let marked = sources(tagged as String)
		guard original.count == marked.count else { throw Failure.syntax }
		var seen = Set<String>()
		return zip(marked, original).compactMap { key, source -> (NSRange, String)? in
			guard let range = ranges[key], seen.insert(key).inserted else { return nil }
			return (range, source)
		}.sorted { $0.0.location < $1.0.location }
	}

	static func localSources(_ text: String) -> Set<String> {
		Set(sources(text).filter { ProjectResourceResolver.Reference($0) != nil })
	}

	// Recovery uses the unsaved editor text. Never read the conflicting file
	// or request access to external projects to reconstruct its attachments.
	static func recover(_ text: String, from source: URL, to target: URL,
						write: (String) throws -> Void) throws -> (plan: Plan, incomplete: Bool) {
		let parent = source.deletingLastPathComponent()
		let budget = ExportImageResource.Budget()
		var images = Images()
		var incomplete = false
		for reference in localSources(text).sorted() {
			let decoded = reference.removingPercentEncoding ?? reference
			let parts = decoded.components(separatedBy: "/")
			guard parts.count == 2, DocumentAssetNaming.candidate(parts[0]) else { continue }
			if let image = ExportImageResource.resolveManagedAsset(source: reference, sourceDirectory: parent, budget: budget) {
				images[reference] = image
			} else {
				incomplete = true
			}
		}
		if !images.isEmpty {
			var writingDocument = false
			do {
				let plan = try Plan(text, images: images).named(for: target)
				try plan.install(beside: target) { updated in
					writingDocument = true
					try write(updated)
				}
				return (plan, incomplete)
			} catch {
				// A failed document write is a save error, not a missing image.
				if writingDocument { throw error }
				incomplete = true
			}
		}
		try write(text)
		return (Plan(original: text, changes: []), incomplete)
	}

	struct Collection: Sendable {
		var images: Images = [:]
		var missing = Set<String>()
		var outside = Set<String>()
	}

	static func collect(_ sources: Set<String>, project: ProjectResourceResolver.Project,
						selected: Images = [:], budget: ExportImageResource.Budget = .init()) -> Collection {
		var result = Collection()
		let boundary = project.websiteRoot ?? project.document.deletingLastPathComponent()
		var scopes: [UUID: ProjectFolder.Access] = [:]
		for source in sources.sorted() {
			if Task.isCancelled { break }
			if let image = selected[source], budget.include(image.data) {
				result.images[source] = image
				continue
			}
			guard let ref = ProjectResourceResolver.Reference(source), budget.canLoad,
				let file = try? project.file(ref, accessFor: { folder in
					if let access = scopes[folder.id] { return access }
					let access = try folder.access()
					scopes[folder.id] = access
					return access
				}), let image = withExtendedLifetime(file, { ExportImageResource.readImage(file.url, budget: budget) })
			else { result.missing.insert(source); continue }
			result.images[source] = image
			if !file.url.pathComponents.starts(with: boundary.pathComponents) { result.outside.insert(file.url.path) }
		}
		return result
	}
}

nonisolated extension DocumentAssets {
	private static func folders(in text: String, beside file: URL) -> [URL] {
		guard text.contains(prefix) || text.contains("-images") else { return [] }
		let parent = file.deletingLastPathComponent()
		return Array(Set(sources(text).compactMap { source -> URL? in
			guard let ref = ProjectResourceResolver.Reference(source), !ref.path.hasPrefix("/") else { return nil }
			let parts = ref.path.components(separatedBy: "/")
			guard parts.count >= 2, !parts.contains(".."), DocumentAssetNaming.candidate(parts[0]) else { return nil }
			let folder = parent.appendingPathComponent(parts[0], isDirectory: true)
			return DocumentAssetNaming.managed(folder) ? folder : nil
		})).sorted { $0.path < $1.path }
	}

	private static func validate(_ folder: URL) throws {
		let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
		let info = try folder.resourceValues(forKeys: keys)
		guard info.isDirectory == true, info.isSymbolicLink != true else { throw Failure.unsafe }
		for entry in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) {
			let values = try entry.resourceValues(forKeys: keys)
			guard values.isRegularFile == true, values.isSymbolicLink != true else { throw Failure.unsafe }
			try DocumentAvailability.requireLocal(entry)
		}
	}

	private static func shared(_ folder: URL, excluding document: URL) throws -> Bool {
		if try DocumentAssetNaming.hasExtras(folder) { return true }
		let parent = document.deletingLastPathComponent()
		let siblings = try FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)
		for sibling in siblings where sibling.standardizedFileURL.path != document.standardizedFileURL.path {
			if sibling.lastPathComponent.hasSuffix(".icloud") { return true }
			guard Document.isLibraryFile(sibling) else { continue }
			guard (try? sibling.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
				let data = try? CoordinatedFileAccess.read(sibling), let text = String(data: data, encoding: .utf8)
			else { return true }
			if text.contains(folder.lastPathComponent) || text.removingPercentEncoding?.contains(folder.lastPathComponent) == true { return true }
		}
		return false
	}

	private static func remove(_ folder: URL) throws {
		try CoordinatedFileAccess.write(folder, options: .forDeleting) { try FileManager.default.removeItem(at: $0) }
	}

	static func duplicate(_ source: URL, to destination: URL) throws {
		try transfer(source, to: destination, duplicate: true)
	}

	static func move(_ source: URL, to target: URL, changed: (Plan) -> Void = { _ in }) throws {
		if source.hasDirectoryPath { return try CoordinatedFileAccess.move(source, to: target) }
		try transfer(source, to: target, duplicate: false, changed: changed)
	}

	private static func transfer(_ source: URL, to target: URL, duplicate: Bool, changed: (Plan) -> Void = { _ in }) throws {
		let data = try CoordinatedFileAccess.read(source)
		let text = String(decoding: data, as: UTF8.self)
		let parent = target.deletingLastPathComponent()
		var renames = [String: String]()
		var transfers: [(URL, URL, Bool)] = []
		do {
			for folder in folders(in: text, beside: source) {
				guard FileManager.default.fileExists(atPath: folder.path) else { continue }
				try validate(folder)
				let old = folder.lastPathComponent
				let legacy = DocumentAssetNaming.legacy(old)
				let name = legacy && !duplicate && !DocumentAssetNaming.exists(parent.appendingPathComponent(old))
					? old : DocumentAssetNaming.available(for: target)
				let next = parent.appendingPathComponent(name, isDirectory: true)
				let copy = try duplicate || shared(folder, excluding: source)
				if copy { try DocumentAssetNaming.copyOwned(folder, to: next) }
				else { try CoordinatedFileAccess.move(folder, to: next) }
				transfers.append((folder, next, copy))
				if legacy && old != name {
					let files = try FileManager.default.contentsOfDirectory(atPath: next.path)
					try DocumentAssetNaming.record(files).write(to: next.appendingPathComponent(DocumentAssetNaming.marker), options: .withoutOverwriting)
				}
				if old != name { renames[old] = name }
			}
			var edits = [Edit]()
			if !renames.isEmpty {
				var used = Set<String>()
				for (range, value) in try destinations(text) {
					guard let slash = value.firstIndex(of: "/"), let old = String(value[..<slash]).removingPercentEncoding,
						let name = renames[old] else { continue }
					used.insert(old)
					edits.append(Edit(range: range, value: name + value[slash...]))
				}
				guard used.count == renames.count else { throw Failure.syntax }
			}
			let plan = Plan(original: text, changes: edits)
			if duplicate {
				try CoordinatedFileAccess.write(target) { try Data(plan.text.utf8).write(to: $0, options: .withoutOverwriting) }
			} else {
				try CoordinatedFileAccess.move(source, to: target)
				if !edits.isEmpty {
					do { _ = try CoordinatedFileAccess.save(plan.text, replacing: data, at: target) }
					catch {
						try? CoordinatedFileAccess.move(target, to: source)
						throw error
					}
					changed(plan)
				}
			}
		} catch {
			for (old, new, copied) in transfers.reversed() {
				if copied { try? remove(new) }
				else { try? CoordinatedFileAccess.move(new, to: old) }
			}
			throw error
		}
	}

	static func purge(_ document: URL) throws {
		var owned = [URL]()
		if !document.hasDirectoryPath {
			let text = String(decoding: try CoordinatedFileAccess.read(document), as: UTF8.self)
			for folder in folders(in: text, beside: document) where FileManager.default.fileExists(atPath: folder.path) {
				try validate(folder)
				if try !shared(folder, excluding: document) { owned.append(folder) }
			}
		}
		try remove(document)
		for folder in owned { try remove(folder) }
	}
}

nonisolated extension DocumentAssets {
	// Folder access from the recovery picker lasts for one read. Match paths relative
	// to that folder first, then a unique filename directly inside it.
	static func locate(_ sources: Set<String>, in folder: URL) -> Images {
		let budget = ExportImageResource.Budget()
		var result: Images = [:]
		let names = Dictionary(grouping: sources) { ProjectResourceResolver.Reference($0)?.filename }
		for source in sources.sorted() {
			if Task.isCancelled { break }
			guard let ref = ProjectResourceResolver.Reference(source) else { continue }
			let path = String(source.prefix { $0 != "#" && $0 != "?" })
			var candidates = [path]
			if names[ref.filename]?.count == 1 {
				candidates.append(ref.filename.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
			}
			for candidate in candidates {
				guard let url = BoundedFile.containedURL(candidate, in: folder),
					let image = ExportImageResource.readImage(url, budget: budget) else { continue }
				result[source] = image
				break
			}
		}
		return result
	}
}
