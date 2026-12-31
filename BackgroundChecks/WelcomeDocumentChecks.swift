import Foundation

enum WelcomeDocumentChecks {
	@MainActor static func run(root: URL) async throws {
		let suite = "Welcome-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let product = URL(fileURLWithPath: "build/Build/Products/Debug/ghostWriter Markdown.app")
		guard let bundle = Bundle(url: product) else { throw CocoaError(.fileNoSuchFile) }
		let sample = try WelcomeDocument.markdown(in: bundle)
		for language in ["en", "de", "de-CH", "es", "nl"] {
			let folder = product.appendingPathComponent("Contents/Resources/\(language).lproj")
			guard let localized = Bundle(url: folder) else { throw CocoaError(.fileNoSuchFile) }
			let text = try WelcomeDocument.markdown(in: localized)
			try verify(text.contains("eBraille") && text.contains("+R") && text.contains("+E"))
			try verify(text == (try String(contentsOf: folder.appendingPathComponent(WelcomeDocument.name + ".md"), encoding: .utf8)))
		}

		let local = DocumentStorage(root: root.appendingPathComponent("Local"))
		func launch() -> DocumentStore {
			DocumentStore(storage: local, defaults: defaults, welcomeBundle: bundle)
		}
		let first = launch()
		try verify(first.documents.count == 1 && first.sessions.isEmpty && first.failure == nil)
		let file = first.documents[0]
		try verify(try String(contentsOf: file, encoding: .utf8) == sample)
		try Data("My edits".utf8).write(to: file)
		try verify(launch().documents == [file])
		do {
			try WelcomeDocument.install(in: local, from: bundle)
			throw CocoaError(.fileWriteUnknown)
		} catch CocoaError.fileWriteFileExists {}
		try verify(try String(contentsOf: file, encoding: .utf8) == "My edits")

		let renamed = local.root.appendingPathComponent("Renamed.md")
		try FileManager.default.moveItem(at: file, to: renamed)
		try verify(launch().documents == [renamed])
		try FileManager.default.removeItem(at: renamed)
		let store = launch()
		try verify(store.documents.isEmpty)
		let draft = try store.editorSessions.untitled(text: sample)
		draft.buffer.text = "Experiment"
		let copy = try store.editorSessions.untitled(text: WelcomeDocument.markdown(in: bundle))
		try verify(copy !== draft && copy.url == nil && copy.buffer.text == sample && copy.buffer.dirty)
		try verify(try local.items(in: local.root).isEmpty)

		let cloud = DocumentStorage(root: root.appendingPathComponent("Cloud"), cloud: true)
		try cloud.prepare()
		let existing = cloud.root.appendingPathComponent(file.lastPathComponent)
		try Data("iCloud edits".utf8).write(to: existing)
		try await store.connectCloud(cloud)
		try verify(store.documents == [existing])
		try verify(try String(contentsOf: existing, encoding: .utf8) == "iCloud edits")
		let restored = DocumentStorage(root: root.appendingPathComponent("Restored"))
		try verify(DocumentStore(storage: restored, defaults: defaults, welcomeBundle: bundle).documents.isEmpty)
		defaults.set(false, forKey: "useICloudLibrary")
		let missing = DocumentStorage(root: root.appendingPathComponent("Missing"))
		let unavailable = DocumentStore(storage: missing, defaults: defaults, welcomeBundle: .main)
		try verify(unavailable.failure != nil && unavailable.documents.isEmpty)
		try verify(try WelcomeDocument.markdown(in: bundle) == sample)
		print("Localized Welcome copies, first launch, edits, rename, deletion, missing resource and simulated cloud connection passed")
	}
}
