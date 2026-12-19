import Foundation

@main struct LibraryChecks {
	@MainActor static func main() async {
		do { try await run() }
		catch { print(error); exit(1) }
	}

	@MainActor static func run() async throws {
		try ThemeContrastChecks.run()
		let name = "ghostWriter-Checks-" + UUID().uuidString
		let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
		let defaults = UserDefaults(suiteName: name)!
		let storage = DocumentStorage(root: temporary)
		let root = storage.root
		defer {
			defaults.removePersistentDomain(forName: name)
			try? FileManager.default.removeItem(at: root)
		}
		try await CustomStylesheetChecks.run(root: root.appendingPathComponent(".styles", isDirectory: true))
		try MarkdownRendererChecks.run(root: root.appendingPathComponent(".renderer", isDirectory: true))
		try await ProjectFolderChecks.run(root: root.appendingPathComponent(".projects", isDirectory: true), defaults: defaults)
		try await ProjectRenderingChecks.run(root: root.appendingPathComponent(".project-render", isDirectory: true), defaults: defaults)
		try await DocumentAssetsChecks.run(root: root.appendingPathComponent(".assets", isDirectory: true), defaults: defaults)
		try DocumentAssetNamingChecks.run(root: root.appendingPathComponent(".attachment-names", isDirectory: true), defaults: defaults)
		try await DocumentImportChecks.run(root: root.appendingPathComponent(".imports", isDirectory: true), defaults: defaults)
		try await WordImportChecks.run(root: root.appendingPathComponent(".word", isDirectory: true), defaults: defaults)
		try await PowerPointImportChecks.run(root: root.appendingPathComponent(".presentations", isDirectory: true), defaults: defaults)
		try await UntitledDocumentChecks.run(root: root.appendingPathComponent(".drafts", isDirectory: true), defaults: defaults)
		try await ExternalDocumentChecks.run(root: root.appendingPathComponent(".external", isDirectory: true), defaults: defaults)
		try ProjectExportChecks.run(root: root.appendingPathComponent(".portable", isDirectory: true))
		try DocumentExportChecks.run(root: root.appendingPathComponent(".exports", isDirectory: true))
		let settings = AppSettings(defaults: defaults)
		try verify(settings.appearance == .system && settings.zoom == 100)
		settings.zoom = 200
		try verify(AppSettings(defaults: defaults).zoom == 200)
		try verify(TextZoom.step(400, by: 1) == 400 && TextZoom.step(75, by: -1) == 75)
		defaults.set("dark", forKey: "appearance")
		try verify(AppSettings(defaults: defaults).appearance == .dark)
		defaults.set("light", forKey: "appearance")
		try verify(AppSettings(defaults: defaults).appearance == .light)
		defaults.set("unknown", forKey: "appearance")
		try verify(AppSettings(defaults: defaults).appearance == .system)
		let store = DocumentStore(storage: storage, defaults: defaults)
		try verify(store.failure == nil, store.failure ?? "")
		store.create("Essays", parent: root, folder: true)
		let essays = store.directory
		store.create("Travel", parent: essays, folder: true)
		let travel = store.directory
		store.create("Kyoto", parent: travel, folder: false)
		let document = store.selected!
		try verify(store.sessions.isEmpty)
		store.sheetDismissed()
		let session = store.session(for: document)!
		let source = "# Kyoto\n\nThe bell at dusk echoes through the garden."
		var snapshots = 0
		session.buffer.readText = {
			snapshots += 1
			return source
		}
		session.buffer.dirty = true
		for _ in 0..<50 { session.changed() }
		try await Task.sleep(for: .milliseconds(850))
		let saved = try String(contentsOf: document, encoding: .utf8)
		try verify(saved == source && snapshots == 1)
		store.create("Kyoto", parent: travel, folder: false)
		try verify(store.failure != nil && store.documents.count == 1)
		store.failure = nil
		for bad in ["..", "../Notes", "a/b", ".hidden", " ", "a:b", ".md"] {
			do {
				_ = try storage.create(bad, in: root, folder: false)
				preconditionFailure("Invalid name accepted")
			} catch LibraryError.invalidName {}
		}
		store.relocate(essays, parent: travel, name: "Circular")
		try verify(store.failure != nil)
		store.failure = nil
		store.duplicate(document)
		try verify(store.documents.count == 2 && store.open(store.selected!)?.buffer.text == source)
		let copy = store.selected!
		store.relocate(copy, parent: root, name: "Travelogue")
		try verify(store.selected?.libraryTitle == "Travelogue")
		store.discard(document)
		try verify(store.deleted.count == 1 && store.documents.count == 1)
		store.create("Kyoto", parent: travel, folder: false)
		store.restore(store.deleted[0])
		try verify(store.selected?.libraryTitle == "Kyoto 2" && store.open(store.selected!)?.buffer.text == source)
		store.discard(essays)
		try verify(store.documents.count == 1 && store.deleted.count == 1)
		store.restore(store.deleted[0])
		try verify(store.documents.count == 3 && store.deleted.isEmpty)
		store.discard(store.documents[0])
		store.purge(store.deleted[0])
		try verify(store.deleted.isEmpty && store.documents.count == 2)
		try verify(store.failure == nil, store.failure ?? "")
		print("Local creation, validation, autosave, duplication, moves, trash and restore passed")
		try await EditorSessionChecks.run(storage: storage, defaults: defaults)
		try EditorPositionChecks.run(storage: storage, defaults: defaults)
		try await DocumentMigrationChecks.run(root: root, defaults: defaults)
		try DocumentMetadataChecks.run(root: root)
		try await DocumentSearchChecks.run(root: root)
		try DocumentSortChecks.run(root: root)
		try DocumentMovementChecks.run(root: root)
		try await SupportStoreChecks.run(defaults: defaults)
	}
}

struct CheckFailure: Error {}

func verify(_ condition: Bool, _ message: String = "", file: String = #fileID, line: Int = #line) throws {
	if !condition {
		print("Failed at \(file) line \(line). \(message)")
		throw CheckFailure()
	}
}
