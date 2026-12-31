import Foundation

nonisolated struct PresentationStyleFile: Codable, Sendable, Equatable, Identifiable {
	let version: Int
	let id: String
	var name: String
	var style: PresentationStyle
	var builtIn: Bool { PowerPointTheme(rawValue: id) != nil || BuiltInExportTheme.find(id) != nil }
	var displayName: String {
		builtIn ? name : BuiltInExportTheme.personalName(name, alongside: PowerPointTheme.allCases.map(\.label))
	}

	init(id: String = UUID().uuidString, name: String, style: PresentationStyle) {
		version = 1
		self.id = id
		self.name = name
		self.style = style
	}

	// Version zero was the preferences array, never a standalone Library file.
	static func legacy(_ data: Data) throws -> [Self] {
		struct Legacy: Decodable {
			let id: String
			let name: String
			let style: PresentationStyle
		}
		return try JSONDecoder().decode([Legacy].self, from: data).map {
			try Self(id: $0.id, name: $0.name, style: $0.style).validated()
		}
	}

	func validated() throws -> Self {
		guard version == 1, UUID(uuidString: id) != nil, style.valid,
			!name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
			!name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
		else { throw PresentationStyleStorage.Failure.invalid }
		return self
	}

	func encoded() throws -> Data {
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys]
		let data = try encoder.encode(validated())
		guard data.count <= PresentationStyleStorage.limit else { throw PresentationStyleStorage.Failure.invalid }
		return data
	}
}
