import Foundation
import Observation

@MainActor @Observable final class PresentationStyleStore {
	struct Entry: Codable, Identifiable, Equatable {
		let id: String
		var name: String
		var style: PresentationStyle
		var builtIn: Bool { PowerPointTheme(rawValue: id) != nil }
	}

	private let defaults: UserDefaults
	private static let builtIns = PowerPointTheme.allCases.map { theme in
		var style = PresentationStyle()
		style.theme = theme
		return Entry(id: theme.rawValue, name: theme.label, style: style)
	}
	private(set) var custom: [Entry]
	private(set) var selectedID: String
	var entries: [Entry] { Self.builtIns + custom }
	var selected: Entry { entries.first { $0.id == selectedID } ?? Self.builtIns[0] }

	init(defaults: UserDefaults) {
		self.defaults = defaults
		let entries = defaults.data(forKey: "presentationStyles").flatMap {
			try? JSONDecoder().decode([Entry].self, from: $0)
		} ?? []
		custom = entries.filter { !$0.builtIn && $0.style.valid }
		selectedID = defaults.string(forKey: "presentationTheme") ?? PowerPointTheme.warmPaper.rawValue
		selectedID = selected.id
	}

	func select(_ id: String) {
		guard entries.contains(where: { $0.id == id }) else { return }
		selectedID = id
		defaults.set(id, forKey: "presentationTheme")
	}

	func validName(_ name: String, renaming id: String? = nil) -> Bool {
		let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
		return !trimmed.isEmpty && !entries.contains {
			$0.id != id && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame
		}
	}

	@discardableResult func save(_ style: PresentationStyle, name: String, replacing id: String? = nil) -> Bool {
		guard style.valid, validName(name, renaming: id) else { return false }
		let entry = Entry(id: id ?? UUID().uuidString,
			name: name.trimmingCharacters(in: .whitespacesAndNewlines), style: style)
		if let id {
			guard let index = custom.firstIndex(where: { $0.id == id }) else { return false }
			custom[index] = entry
		} else {
			custom.append(entry)
		}
		persist()
		select(entry.id)
		return true
	}

	func delete(_ id: String) {
		guard let entry = custom.first(where: { $0.id == id }) else { return }
		custom.removeAll { $0.id == id }
		if selectedID == id { select(entry.style.theme.rawValue) }
		persist()
	}

	private func persist() {
		if let data = try? JSONEncoder().encode(custom) {
			defaults.set(data, forKey: "presentationStyles")
		}
	}
}
