import Foundation

enum DocumentLanguageChecks {
	@MainActor static func run(root: URL) async throws {
		let suite = "Language-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let settings = AppSettings(defaults: defaults)
		settings.renderSound = false
		let storage = DocumentStorage(root: root.appendingPathComponent("Library", isDirectory: true))
		let store = DocumentStore(storage: storage, defaults: defaults)
		try verify(!DocumentLanguage.resolvedTag("").isEmpty)
		for tag in DocumentLanguage.commonTags { try verify(DocumentLanguage.customTag(tag) == tag) }
		try verify(DocumentLanguage.customTag(" es_mx ") == "es-MX")
		try verify(DocumentLanguage.customTag("zh-hant-tw") == "zh-Hant-TW")
		try verify(DocumentLanguage.customTag("de-ch-u-co-phonebk") == "de-CH-u-co-phonebk")
		for invalid in ["", "e", "en--US", "en-US-", "de-@", "en-US-US", "es-x", "en-u", "fr-12345-12345"] {
			try verify(DocumentLanguage.customTag(invalid) == nil, invalid)
		}

		let source = "# Hola\n\nUn mensaje."
		let draft = try store.editorSessions.untitled(text: source)
		draft.setLanguage("es-MX")
		let file = root.appendingPathComponent("Story.md")
		try store.editorSessions.saveDraft(draft, to: ExternalMarkdownDocument(file, creating: true), replacing: false)
		store.finish(draft)
		let external = try store.editorSessions.openExternal(file)
		try verify(external.details.language == "es-MX")
		external.setLanguage("de-CH")
		store.finish(external)
		let reopened = try store.editorSessions.openExternal(file)
		try verify(reopened.details.language == "de-CH")
		try verify(try Data(contentsOf: file) == Data(source.utf8))
		try store.saveToLibrary(reopened, name: "Chapter", parent: storage.root)
		guard let url = reopened.libraryURL else { throw CheckFailure() }
		try verify(store.metadata.details(for: url).language == "de-CH")
		try verify(!reopened.buffer.dirty)
		settings.liveRendering = false
		reopened.render.render(reopened, settings: settings, fontSize: 16, explicit: false)
		try await waitForLanguage("de-CH", in: reopened)
		store.setLanguage("es-MX", for: url)
		try verify(reopened.details.language == "es-MX")
		try verify(reopened.render.page?.html.contains("lang=\"de-CH\"") == true)
		reopened.render.render(reopened, settings: settings, fontSize: 16, explicit: false)
		try await waitForLanguage("es-MX", in: reopened)
		settings.liveRendering = true
		reopened.setLanguage("nl-NL")
		try await waitForLanguage("nl-NL", in: reopened)
		let language = reopened.details.language
		var export = DocumentExporter()
		export.format = .html
		let html = root.appendingPathComponent("Story.html")
		try export.write(source: url, to: html, language: language)
		try verify(try String(contentsOf: html, encoding: .utf8).contains("lang=\"nl-NL\""))
		for (tag, grade) in [("nl-NL", BrailleGrade.dutchUncontracted), ("de-CH", .germanGrade1), ("es-MX", .spanishGrade1)] {
			export.setEBrailleDefaults(settings.eBrailleMetadataDefaults, language: tag)
			try verify(export.eBraille.grade == grade && settings.brfOptions(for: tag).grade == grade)
		}
		store.finish(reopened)
		guard let renamed = store.relocate(url, parent: storage.root, name: "Renamed") else { throw CheckFailure() }
		let next = DocumentStore(storage: storage, defaults: defaults)
		try verify(next.metadata.details(for: renamed).language == language)
		next.setLanguage("", for: renamed)
		try verify(next.metadata.details(for: renamed).language.isEmpty)
		try verify(try Data(contentsOf: renamed) == Data(source.utf8))
		let original = try next.editorSessions.openExternal(file)
		try verify(original.details.language == "de-CH")
		original.setLanguage("")
		next.finish(original)
		try verify(try next.editorSessions.openExternal(file).details.language.isEmpty)
		print("Document language, external and Library persistence, manual and live render, HTML and braille choices passed")
	}

	@MainActor private static func waitForLanguage(_ tag: String, in session: EditorSession) async throws {
		for _ in 0..<150 {
			if session.render.page?.html.contains("lang=\"\(tag)\"") == true { return }
			try await Task.sleep(for: .milliseconds(20))
		}
		try verify(false, session.render.error ?? "Missing render language \(tag)")
	}
}
