import Foundation

nonisolated struct CustomStylesheet: Codable, Equatable, Sendable {
	private(set) var filename: String
	private var bookmark: Data
	var savedID: UUID?
	var displayName: String?
	var styleDescription: String?

	struct Draft: Identifiable {
		let file: CustomStylesheet
		let importing: Bool
		var name: String
		var description: String
		var id: UUID? { file.savedID }

		init(file: CustomStylesheet, name: String, importing: Bool) {
			self.file = file
			self.importing = importing
			self.name = name
			description = file.styleDescription ?? ""
		}
	}

	enum RenameFailure: LocalizedError {
		case empty, duplicate, missing

		var errorDescription: String? {
			switch self {
			case .empty: String(localized: "Enter a stylesheet name.")
			case .duplicate: String(localized: "This stylesheet name is in use. Choose another name.")
			case .missing: String(localized: "This stylesheet is no longer in Styler. Choose another stylesheet.")
			}
		}
	}

	enum Failure: LocalizedError {
		case unavailable(String), unreadable(String), linked(String)
		var errorDescription: String? {
			switch self {
			case .unavailable(let name):
				String(localized: "Could not open \(name). Choose the stylesheet again or select another document style.")
			case .unreadable(let name):
				String(localized: "Could not read \(name). Choose a UTF-8 CSS file.")
			case .linked(let name):
				String(localized: "\(name) references other files. Choose a self-contained CSS file.")
			}
		}
	}

	init(url: URL) throws {
		filename = url.lastPathComponent
		_ = try Self.contents(at: url)
		bookmark = try Self.bookmark(for: url)
	}

	private static func bookmark(for url: URL) throws -> Data {
		do {
			return try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
										includingResourceValuesForKeys: nil, relativeTo: nil)
		} catch { throw Failure.unavailable(url.lastPathComponent) }
	}

	private func resolvedURL(stale: inout Bool) throws -> URL {
		do {
			return try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
							relativeTo: nil, bookmarkDataIsStale: &stale)
		} catch { throw Failure.unavailable(filename) }
	}

	func withFile<T>(_ action: (URL) throws -> T) throws -> T {
		var stale = false
		let url = try resolvedURL(stale: &stale)
		let granted = url.startAccessingSecurityScopedResource()
		defer { if granted { url.stopAccessingSecurityScopedResource() } }
		guard FileManager.default.fileExists(atPath: url.path) else { throw Failure.unavailable(filename) }
		return try action(url)
	}

	@concurrent static func imported(from url: URL, existing: [Self]) async throws -> Self {
		let access = url.startAccessingSecurityScopedResource()
		defer { if access { url.stopAccessingSecurityScopedResource() } }
		var file = try Self(url: url)
		let target = url.standardizedFileURL.resolvingSymlinksInPath()
		for entry in existing {
			try Task.checkCancellation()
			var stale = false
			if let source = try? entry.resolvedURL(stale: &stale),
				source.standardizedFileURL.resolvingSymlinksInPath().path == target.path {
				file.savedID = entry.savedID
				file.displayName = entry.displayName
				file.styleDescription = entry.styleDescription
				return file
			}
		}
		file.savedID = UUID()
		return file
	}

	mutating func read() throws -> String {
		var stale = false
		let url = try resolvedURL(stale: &stale)
		let granted = url.startAccessingSecurityScopedResource()
		defer { if granted { url.stopAccessingSecurityScopedResource() } }
		let css = try Self.contents(at: url)
		if stale { bookmark = try Self.bookmark(for: url) }
		filename = url.lastPathComponent
		return css
	}

	static func contents(at url: URL) throws -> String {
		let name = url.lastPathComponent
		guard url.isFileURL, url.pathExtension.lowercased() == "css" else { throw Failure.unreadable(name) }
		let data: Data
		do { data = try Data(contentsOf: url, options: .mappedIfSafe) }
		catch { throw Failure.unavailable(name) }
		guard let css = String(data: data, encoding: .utf8) else { throw Failure.unreadable(name) }
		return try validatedCSS(css, name: name)
	}

	mutating func portable() throws -> PortableStylesheet {
		guard let savedID else { throw RenameFailure.missing }
		let css = try read()
		return try PortableStylesheet(id: savedID, name: displayName ?? filename,
			description: styleDescription, css: css).validated()
	}

	static func validatedCSS(_ source: String, name: String) throws -> String {
		var css = source
		guard !css.contains("\0"),
				css.range(of: "</style", options: .caseInsensitive) == nil else { throw Failure.unreadable(name) }
		if css.first == "\u{feff}" { css.removeFirst() }
		// Ignore commented imports. Embedded data and in-document fragments are self-contained.
		// Never translate a relative URL into a path on the author's Mac.
		let tokens = css.replacingOccurrences(
			of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
		if tokens.range(of: #"(?i)@import\b|\burl\s*\(\s*['"]?(?!['"\s]|data:|#|\))"#,
						options: .regularExpression) != nil {
			throw Failure.linked(name)
		}
		return css
	}
}
