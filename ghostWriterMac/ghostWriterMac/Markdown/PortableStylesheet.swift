import Foundation

// The identifier follows a style across renames. Only the Mac keeps the source bookmark.
nonisolated struct PortableStylesheet: Codable, Equatable, Sendable, Identifiable {
	let version: Int
	let id: UUID
	let name: String
	let description: String?
	let css: String

	init(id: UUID, name: String, description: String?, css: String) {
		version = 1
		self.id = id
		self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
		let text = description?.trimmingCharacters(in: .whitespacesAndNewlines)
		self.description = text == "" ? nil : text
		self.css = css
	}

	static let suffix = ".ghostwriter-css.json"
	static func recognizes(_ name: String) -> Bool {
		name.hasSuffix(suffix) && !name.hasPrefix(".") &&
			!name.dropLast(suffix.count).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
	}

	var legacyFilename: String { id.uuidString + Self.suffix }

	func validated() throws -> Self {
		guard version == 1, !name.isEmpty, !name.contains("\0"), description?.contains("\0") != true,
			name == name.trimmingCharacters(in: .whitespacesAndNewlines),
			try CustomStylesheet.validatedCSS(css, name: name) == css else {
			throw StylesheetStorage.Failure.invalid
		}
		return self
	}

	func encoded() throws -> Data {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
		let data = try encoder.encode(validated())
		guard data.count <= StylesheetStorage.limit else { throw StylesheetStorage.Failure.tooLarge }
		return data
	}
}
