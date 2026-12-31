import Foundation

enum WordStylesheetChecks {
	static func checkCollectionStyle(_ url: URL) throws -> WordExportTheme {
		let theme = try WordExportTheme.load(from: url)
		try verify(theme.headings?.count == 6 && (theme.body?.size ?? 0) >= 12, url.lastPathComponent)
		if url.lastPathComponent == "LargePrint.json" {
			try verify(theme == WordExportTheme.decode(Data(WordStylesheetLoader.largePrint.utf8)))
		}
		for style in [theme.body, theme.quote, theme.list, theme.table, theme.title, theme.subtitle, theme.code] + (1...6).map({ theme.headings?[String($0)] }) {
			if let ink = style?.color {
				try verify(PowerPointTheme.contrastRatio(foreground: ink, background: "FFFFFF") >= 4.5, url.lastPathComponent)
			}
		}
		return theme
	}

	static func run(root: URL, defaults: UserDefaults) async throws {
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let folder = WordStylesheetLoader.directory(in: storage.root)
		typealias Loader = WordStylesheetLoader
		let fresh = try await Loader.choices(in: storage.root, installExample: false)
		try verify(fresh.isEmpty && Loader.combined(fresh).count == 9)
		try verify(!FileManager.default.fileExists(atPath: folder.path))
		try verify(try await Loader.choices(in: storage.root, installExample: false).isEmpty)
		for theme in BuiltInExportTheme.allCases {
			let selected = try await Loader.loadSelection(theme.id, in: root)
			try verify(try selected == theme.wordStyle())
			guard let preview = WordStylesheetPreviewRenderer.Selection(root: root, filename: theme.id, entries: []) else { throw CheckFailure() }
			let document = try await WordStylesheetPreviewRenderer.document(for: preview)
			try verify(!document.isEmpty)
			do {
				try await Loader.delete(Loader.Choice(filename: theme.id), in: root)
				throw CheckFailure()
			} catch is WordThemeError {}
		}
		let choices = try await WordStylesheetLoader.choices(in: storage.root)
		// The standalone runner links to the built app. Exercise duplication with its regular file.
		let bundled = try BuiltInExportTheme.evergreen.resource("json").resolvingSymlinksInPath()
		let copied = try await Loader.add(bundled, in: root, name: "Evergreen")
		let duplicated = try await Loader.choices(in: root)
		guard let copy = duplicated.first(where: { $0.id == copied }) else { throw CheckFailure() }
		try verify(copy.builtIn == nil && copy.name != BuiltInExportTheme.evergreen.name)
		try verify(try await Loader.loadSelection(copied, in: root) == BuiltInExportTheme.evergreen.wordStyle())
		try await Loader.delete(copy, in: root)
		try verify(choices.count == 1 && choices.first?.error == nil)
		try verify(Loader.combined(choices).count == 9)
		try verify(Loader.selectionID("Large Print.json", in: choices) == BuiltInExportTheme.largePrint.id)
		let sample = folder.appendingPathComponent("Large Print.json")
		let old = try Data(contentsOf: sample)
		try Data(#"{"version":1,"body":{"size":21}}"#.utf8).write(to: sample)
		let modified = try await Loader.choices(in: root)
		try verify(Loader.combined(modified).count == 10 && Loader.selectionID("Large Print.json", in: modified) == "Large Print.json")
		try verify(try await Loader.loadSelection("Large Print.json", in: root)?.body?.size == 21)
		try old.write(to: sample)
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
		try await checkPreviews(root: storage.root)
		try await checkManagement(root: storage.root)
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
		print("Word stylesheet import, duplication, rename, deletion, recovery, validation, folder protection and preferences passed")
	}

	private static func checkPreviews(root: URL) async throws {
		typealias Preview = WordStylesheetPreviewRenderer
		let entries = try await WordStylesheetLoader.choices(in: root)
		guard let standard = Preview.Selection(root: root, filename: "", entries: entries),
			let large = Preview.Selection(root: root, filename: "Large Print.json", entries: entries) else {
			throw CheckFailure()
		}
		for filename in [nil, "Missing.json", "Invalid.json"] {
			try verify(Preview.Selection(root: root, filename: filename, entries: entries) == nil)
		}
		for selection in [standard, large] {
			let data = try await Preview.document(for: selection)
			let xml = try WordExportChecks.documentXML(data)
			for part in ["After Midnight", "Heading1", "Heading2", "Heading3", "w:numPr", "Quote", "HTMLPreformatted"] {
				try verify(xml.contains(part), part)
			}
			let parts = try WordPackage.entries(from: data, paths: ["word/styles.xml"])
			let styles = String(decoding: parts["word/styles.xml"] ?? Data(), as: UTF8.self)
			try verify(styles.contains("w:ascii=\"Arial\"") == (selection == large))
		}
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			return try await Preview.render(large)
		}
		do {
			_ = try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}
		print("Word preview sample, selection, styles and cancellation passed")
	}

	private static func checkManagement(root: URL) async throws {
		typealias Loader = WordStylesheetLoader
		let folder = Loader.directory(in: root)
		let source = root.appendingPathComponent("Viaje.json")
		let data = Data(#"{"version":1,"body":{"font":"Georgia","size":17}}"#.utf8)
		try data.write(to: source)
		let filename = try await Loader.add(source, in: root)
		try verify(filename == "Viaje.json")
		try verify(try Data(contentsOf: folder.appendingPathComponent(filename)) == data)
		func entry(_ id: String) async throws -> Loader.Choice {
			guard let match = try await Loader.choices(in: root).first(where: { $0.id == id }) else { throw CheckFailure() }
			return match
		}
		let original = try await entry(filename)
		let url = try Loader.file(original, in: root)
		try verify(url == folder.appendingPathComponent(filename))
		for invalid in ["", ".", "../Escape", "a/b", "Large Print", "VIAJE", "Standard Word output"] {
			do {
				_ = try await Loader.rename(original, to: invalid, in: root)
				throw CheckFailure()
			} catch is WordThemeError {}
		}
		let copy = try await Loader.add(url, in: root, name: "Copia", original: original)
		try verify(copy == "Copia.json" && FileManager.default.fileExists(atPath: url.path))
		let renamed = try await Loader.rename(original, to: "Guía.json", in: root)
		try verify(renamed == "Guía.json" && !FileManager.default.fileExists(atPath: url.path))
		try verify(try await Loader.loadSelection(renamed, in: root)?.body?.size == 17)
		let stale = try await entry(copy)
		let changed = folder.appendingPathComponent(copy)
		try Data(Loader.largePrint.utf8).write(to: changed, options: .atomic)
		do {
			try await Loader.delete(stale, in: root)
			throw CheckFailure()
		} catch is WordThemeError {}
		try verify(try await Loader.loadSelection(copy, in: root)?.body?.size == 18)
		try await Loader.delete(entry(copy), in: root)
		try await Loader.delete(entry(renamed), in: root)
		try verify(try Data(contentsOf: source) == data)
		for invalid in [Data("{}".utf8), Data(repeating: 0, count: WordExportTheme.maximumBytes + 1)] {
			try invalid.write(to: source)
			do {
				_ = try await Loader.add(source, in: root)
				throw CheckFailure()
			} catch is WordThemeError {}
			try verify(!FileManager.default.fileExists(atPath: url.path))
		}
		try data.write(to: source)
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			return try await Loader.add(source, in: root)
		}
		do {
			_ = try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}
		try verify(!FileManager.default.fileExists(atPath: url.path))
		let remaining = try await Loader.choices(in: root)
		try verify(remaining.map(\.filename) == ["Invalid.json", "Large Print.json"])
		try verify(remaining.first?.error != nil && remaining.last?.error == nil)
	}
}
