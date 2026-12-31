import Foundation

// Persist the file reference, never the author's CSS or a sandbox path.
nonisolated enum DocumentStyle: Codable, Equatable, Sendable {
	case ghostWriter, standard, theme(BuiltInStylesheet), custom(CustomStylesheet), none

	enum Choice: Equatable, Sendable {
		case ghostWriter, standard, theme(BuiltInStylesheet), custom, none

		var label: String {
			switch self {
			case .ghostWriter: "ghostWriter"
			case .standard: String(localized: "Standard")
			case .theme(let theme): theme.name
			case .custom: String(localized: "Custom")
			case .none: String(localized: "None")
			}
		}
	}

	var choice: Choice {
		switch self {
		case .ghostWriter: .ghostWriter
		case .standard: .standard
		case .theme(let theme): .theme(theme)
		case .custom: .custom
		case .none: .none
		}
	}

	// Reopen on each render/export. A moved file may need a renewed bookmark.
	mutating func resolve() throws -> HTMLExportStyle {
		switch self {
		case .ghostWriter: return .ghostWriter
		case .standard: return .standard
		case .theme(let theme): return .theme(theme)
		case .none: return .none
		case .custom(var file):
			let css = try file.read()
			self = .custom(file)
			return .custom(css)
		}
	}
}

extension DocumentStyle {
	nonisolated enum Key: Hashable, Sendable {
		case ghostWriter, standard, theme(BuiltInStylesheet), saved(UUID), none, external, choose, inherited
	}

	nonisolated var key: Key {
		switch self {
		case .ghostWriter: .ghostWriter
		case .standard: .standard
		case .theme(let theme): .theme(theme)
		case .custom(let file): file.savedID.map(Key.saved) ?? .external
		case .none: .none
		}
	}

	nonisolated var name: String {
		if case .custom(let file) = self { return file.displayName ?? file.filename }
		return choice.label
	}

	nonisolated var styleDescription: String? {
		switch self {
		case .ghostWriter:
			String(localized: "A centered column of sans-serif text with generous line spacing and blue links. Green headings stand out against cream in Light Mode and dark brown in Dark Mode.")
		case .standard:
			String(localized: "A simple, centered layout with sans-serif text, bold headings and blue links. Dark text on white switches to light text on charcoal in Dark Mode.")
		case .theme(let theme): theme.description
		case .none:
			String(localized: "The browser or reading app supplies the fonts, colors and spacing.")
		case .custom(let file):
			file.styleDescription
		}
	}

	nonisolated struct Entry: Identifiable, Equatable, Sendable {
		let style: DocumentStyle
		let name: String
		var id: Key { style.key }
	}

	nonisolated static let builtIns: [DocumentStyle] = [.ghostWriter, .standard] + BuiltInStylesheet.allCases.map(DocumentStyle.theme)

	nonisolated static func entries(_ files: [CustomStylesheet]) -> [Entry] {
		let styles = builtIns + files.map(DocumentStyle.custom) + [.none]
		var names = Set<String>()
		return styles.map { style in
			var name = style.name
			var number = 1
			while !names.insert(name.lowercased()).inserted {
				number += 1
				name = "\(style.name) (\(number))"
			}
			return Entry(style: style, name: name)
		}
	}
}

extension DocumentStyle {
	@concurrent func sampleDocument() async throws -> String {
		let sample = String(localized: """
		# The Midnight Library

		At **midnight**, a light appears in the *west wing*. See the [reading list](#books).

		## After hours

		- Follow the lanterns.
		- Leave the door ajar.

		> Every book remembers its last reader.

		Use `shelf.find("Ghosts")` to locate a book.

		| Book | Shelf |
		| --- | --- |
		| The Silent Bell | 13 |
		| A Haunted Atlas | 27 |
		""")
		var style = self
		let resolved = try style.resolve()
		return HTMLTemplate.document(title: String(localized: "The Midnight Library"), language: Bundle.main.preferredLocalizations.first ?? "en",
			body: MarkdownRenderer.html(from: sample), baseFontPointSize: 16, baseStyle: resolved)
	}
}
