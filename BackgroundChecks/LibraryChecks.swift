import Foundation

@main struct LibraryChecks {
	@MainActor static func main() async {
		do { try await run() }
		catch { print(error); exit(1) }
	}

	@MainActor static func run() async throws {
		try ThemeContrastChecks.run()
		try MarkdownSyntaxChecks.run()
		try await BrailleTranslationChecks.run()
		let name = "ghostWriter-Checks-" + UUID().uuidString
		let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
		let defaults = UserDefaults(suiteName: name)!
		let storage = DocumentStorage(root: temporary)
		let root = storage.root
		defer {
			defaults.removePersistentDomain(forName: name)
			try? FileManager.default.removeItem(at: root)
		}
		try FeedbackMailDraftChecks.run()
		try await WelcomeDocumentChecks.run(root: root.appendingPathComponent(".welcome", isDirectory: true))
		try await LibraryStorageLocationsChecks.run(root: root.appendingPathComponent(".locations", isDirectory: true))
		try await BRFWriterChecks.run(root: root.appendingPathComponent(".brf", isDirectory: true))
		try await StylesheetLibraryChecks.run(root: root.appendingPathComponent(".stylesheet-library", isDirectory: true))
		try await StylesheetStorageChecks.run(root: root.appendingPathComponent(".portable-css", isDirectory: true))
		try await CustomStylesheetChecks.run(root: root.appendingPathComponent(".styles", isDirectory: true))
		try MarkdownRendererChecks.run(root: root.appendingPathComponent(".renderer", isDirectory: true))
		try await ProjectFolderChecks.run(root: root.appendingPathComponent(".projects", isDirectory: true), defaults: defaults)
		try await ProjectRenderingChecks.run(root: root.appendingPathComponent(".project-render", isDirectory: true), defaults: defaults)
		try await DocumentAssetsChecks.run(root: root.appendingPathComponent(".assets", isDirectory: true), defaults: defaults)
		try DocumentAssetNamingChecks.run(root: root.appendingPathComponent(".attachment-names", isDirectory: true), defaults: defaults)
		try await DocumentImportChecks.run(root: root.appendingPathComponent(".imports", isDirectory: true), defaults: defaults)
		try await WordImportChecks.run(root: root.appendingPathComponent(".word", isDirectory: true), defaults: defaults)
		try await PowerPointImportChecks.run(root: root.appendingPathComponent(".presentations", isDirectory: true), defaults: defaults)
		try WordExportChecks.run(root: root.appendingPathComponent(".word-export", isDirectory: true))
		try TaggedPDFExportChecks.run(root: root.appendingPathComponent(".pdf-export", isDirectory: true))
		try await PresentationStyleChecks.run(root: root.appendingPathComponent(".style-checks", isDirectory: true), defaults: defaults)
		try await PresentationStyleStorageChecks.run(root: root.appendingPathComponent(".style-storage", isDirectory: true), defaults: defaults)
		try await PowerPointExportChecks.run(root: root.appendingPathComponent(".presentation-export", isDirectory: true))
		try EPUBExportChecks.run(root: root.appendingPathComponent(".epub-export", isDirectory: true))
		try await EBrailleWriterChecks.run(root: root.appendingPathComponent(".ebraille", isDirectory: true))
		try SmartPunctuationChecks.run()
		try await WordStylesheetChecks.run(root: root.appendingPathComponent(".word-styles", isDirectory: true), defaults: defaults)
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
		store.sheet = .folder(root)
		store.create("Essays", parent: root, folder: true)
		guard let essays = store.selected else { throw CheckFailure() }
		try verify(essays.hasDirectoryPath && store.directory == root && store.selectedDocument == nil)
		try verify(store.visible.contains(essays) && !store.openParent())
		store.activateItem(essays)
		try verify(store.visible.isEmpty && store.openParent() && store.selected == essays)
		store.activateItem(essays)
		store.sheet = .folder(essays)
		store.create("Travel", parent: essays, folder: true)
		guard let travel = store.selected else { throw CheckFailure() }
		try verify(store.directory == essays && store.visible == [travel] && store.sidebarExpansion.contains(essays))
		store.activateItem(travel)
		try verify(store.directory == travel && store.selected == nil)
		try verify(store.openParent() && store.selected == travel)
		try verify(store.openParent() && store.selected == essays)
		store.navigate(.all)
		try verify(store.selected == nil && !store.visible.contains(essays) && !store.openParent())
		store.navigate(.folder(travel))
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
		try checkLibraryExtensions(root: root.appendingPathComponent(".extensions", isDirectory: true), defaults: defaults)
		try DocumentMetadataChecks.run(root: root)
		try await DocumentSearchChecks.run(root: root)
		try DocumentSortChecks.run(root: root)
		try await LibraryRecentsChecks.run(root: root.appendingPathComponent(".recents", isDirectory: true))
		try await LibraryUndoChecks.run(root: root.appendingPathComponent(".undo", isDirectory: true))
		try DocumentMovementChecks.run(root: root)
		try await CompilationExportSettingsChecks.run(root: root.appendingPathComponent(".compilation-settings", isDirectory: true))
		try await CompilationSelectionChecks.run(root: root.appendingPathComponent(".compilations", isDirectory: true))
		try await CompilationSourceChecks.run(root: root.appendingPathComponent(".sources", isDirectory: true))
		try await CompilationDocumentChecks.run(root: root.appendingPathComponent(".chapters", isDirectory: true))
		try await CompilationResourceChecks.run(root: root.appendingPathComponent(".assets", isDirectory: true))
		try await CompilationTextExportChecks.run(root: root.appendingPathComponent(".text-export", isDirectory: true))
		try await CompilationHTMLExportChecks.run(root: root.appendingPathComponent(".html-export", isDirectory: true))
		try await CompilationWordExportChecks.run(root: root.appendingPathComponent(".word-export", isDirectory: true))
		try await CompilationPDFExportChecks.run(root: root.appendingPathComponent(".pdf-export", isDirectory: true))
		try await CompilationEPUBExportChecks.run(root: root.appendingPathComponent(".epub-export", isDirectory: true))
		try await CompilationPowerPointExportChecks.run(root: root.appendingPathComponent(".pptx-export", isDirectory: true))
		try await CompilationBRFExportChecks.run(root: root.appendingPathComponent(".brf-compilation", isDirectory: true))
		try await CompilationEBrailleExportChecks.run(root: root.appendingPathComponent(".ebrl-compilation", isDirectory: true))
		try await DocumentLanguageChecks.run(root: root.appendingPathComponent(".languages", isDirectory: true))
		try await FolderCountChecks.run(root: root.appendingPathComponent(".statistics", isDirectory: true))
		try await SupportStoreChecks.run(defaults: defaults)
	}

	@MainActor private static func checkLibraryExtensions(root: URL, defaults: UserDefaults) throws {
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let folder = try storage.create("Chapters", in: storage.root, folder: true)
		let extensions = ["md", "markdown", "mDown", "TXT"]
		for ext in extensions + ["json"] {
			try Data(ext.utf8).write(to: folder.appendingPathComponent("Original." + ext))
		}
		let store = DocumentStore(storage: storage, defaults: defaults)
		try verify(store.documents.count == extensions.count)
		for ext in extensions {
			let file = folder.appendingPathComponent("Original." + ext)
			try verify(store.documents.contains(file))
			store.duplicate(file)
			try verify(store.selected?.lastPathComponent == "Original copy." + ext)
			guard let renamed = store.relocate(file, parent: folder, name: "New." + ext),
				let moved = store.relocate(renamed, parent: storage.root, name: renamed.libraryTitle)
			else { throw CheckFailure() }
			try verify(moved.lastPathComponent == "New." + ext)
			store.discard(moved)
			guard let deleted = store.deleted.first else { throw CheckFailure() }
			try verify(deleted.lastPathComponent == "New." + ext)
			try Data("Existing".utf8).write(to: moved)
			store.restore(deleted)
			guard let restored = store.selected else { throw CheckFailure() }
			try verify(restored.lastPathComponent == "New 2." + ext)
			try verify(try String(contentsOf: restored, encoding: .utf8) == ext)
		}
		let destination = root.deletingLastPathComponent().appendingPathComponent(".extension-copy", isDirectory: true)
		try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
		let transfer = try DocumentMigration(source: storage.root, destination: destination, folderName: "Copy").copy()
		try verify(transfer.paths.count == extensions.count * 3)
		for ext in extensions {
			let file = transfer.folder.appendingPathComponent("Chapters/Original copy." + ext)
			try verify(try Data(contentsOf: file) == Data(ext.utf8))
		}
		print("Library extensions, moves, duplicates, restore collisions and migration passed")
	}
}

struct CheckFailure: Error {}

func verify(_ condition: Bool, _ message: String = "", file: String = #fileID, line: Int = #line) throws {
	if !condition {
		print("Failed at \(file) line \(line). \(message)")
		throw CheckFailure()
	}
}
