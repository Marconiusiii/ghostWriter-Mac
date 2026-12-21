import Foundation

enum WordStylesheetChecks {
	static func run(root: URL, defaults: UserDefaults) async throws {
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let folder = WordStylesheetLoader.directory(in: storage.root)
		let choices = try await WordStylesheetLoader.choices(in: storage.root)
		try verify(choices.count == 1 && choices.first?.error == nil)
		let theme = try await WordStylesheetLoader.loadSelection("Large Print.json", in: storage.root)
		try verify(theme?.body?.size == 18)
		try verify(try storage.items(in: storage.root).isEmpty)
		try Data(#"{"version":1,"invalid":true}"#.utf8).write(to: folder.appendingPathComponent("Invalid.json"))
		for name in ["Invalid.json", "../Other.json", "Missing.json"] {
			do {
				_ = try await WordStylesheetLoader.loadSelection(name, in: storage.root)
				throw CheckFailure()
			} catch is WordThemeError {}
		}
		let unrelated = folder.appendingPathComponent("Keep.md")
		try Data("Notes".utf8).write(to: unrelated)
		try verify(try storage.items(in: storage.root).contains(folder))
		let settings = AppSettings(defaults: defaults)
		try verify(!settings.usesSmartPunctuation && settings.thematicSeparator == .none && settings.wordStylesheet.isEmpty)
		settings.wordStylesheet = "Large Print.json"
		settings.thematicSeparator = .spacedPeriods
		settings.usesSmartPunctuation = true
		let saved = AppSettings(defaults: defaults)
		try verify(saved.wordStylesheet == "Large Print.json" && saved.thematicSeparator == .spacedPeriods && saved.usesSmartPunctuation)
		print("Word stylesheet discovery, validation, folder protection and preferences passed")
	}
}
