import AppKit
import SwiftUI

enum LibraryStorageLocationsChecks {
	@MainActor private static func checkOrders(root: URL) async throws {
		let suite = UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let local = DocumentStorage(root: root.appendingPathComponent("On My Mac"))
		let cloud = DocumentStorage(root: root.appendingPathComponent("Cloud Drive"), cloud: true)
		var folders = [URL]()
		for storage in [local, cloud] {
			try storage.prepare()
			let book = try storage.create("Magnificent Owls", in: storage.root, folder: true)
			let chapter = try storage.create("Part One", in: book, folder: true)
			for folder in [storage.root, book, chapter] {
				folders.append(folder)
				for title in ["Chapter 1", "Chapter 2", "Chapter 3"] {
					_ = try storage.create(title, in: folder, folder: false)
				}
			}
		}
		var expected = [URL: [URL]]()
		for mode in [LibraryPresentation.list, .columns] {
			let store = DocumentStore(storage: local, defaults: defaults)
			try await store.connectCloud(cloud, startup: true)
			store.setPresentation(mode)
			@Bindable var browser = store
			let field = $browser.sort.field
			for (index, folder) in folders.enumerated() {
				store.navigate(.folder(folder))
				try verify(store.directory == folder)
				if let saved = expected[folder] {
					try verify(field.wrappedValue == .manual && store.visible == saved)
				} else {
					try verify(field.wrappedValue == .modified)
					field.wrappedValue = .manual
				}
				let rows = store.visible
				let file = rows[1]
				store.select(file)
				try verify(store.sort.field == .manual && store.canReorder(file))
				try verify(store.siblings(of: file) == rows)
				let order = store.currentOrder(for: file, selection: store.selection)
				try verify(DocumentStep.allCases.allSatisfy { order?.placement(for: $0) != nil })
				let up = index.isMultiple(of: 2)
				// The VoiceOver cursor can be on a different file than the table selection.
				store.select(rows[0])
				try verify(store.moveFromKeyboard(up ? .up : .down, focusedRow: file))
				var moved = rows
				moved.swapAt(1, up ? 0 : 2)
				try verify(store.visible == moved && store.selected == file)
				try verify(store.moveFromKeyboard(up ? .down : .up, focusedRow: nil))
				try verify(store.visible == rows)
				store.select(nil)
				try verify(store.moveFromKeyboard(.bottom, focusedRow: file))
				try verify(store.visible.last == file)
				try verify(store.moveFromKeyboard(.top, focusedRow: file))
				try verify(store.visible.first == file)
				if !up {
					try verify(store.moveFromKeyboard(.down, focusedRow: file))
					try verify(store.moveFromKeyboard(.down, focusedRow: file))
				}
				try verify(store.visible == moved)
				expected[folder] = moved
			}
		}
		print("Manual movement in both views across local and cloud roots, sidebar folders, nested folders and relaunch passed")
	}

	@MainActor private final class Access {
		var account: NSString? = "first"
		var url: URL
		var resolveFails = false
		var starts = 0
		var changeDuringLookup = false
		init(_ url: URL) { self.url = url }

		var provider: CloudLibraryAccess {
			CloudLibraryAccess(identity: { self.account }, resolve: {
				if self.resolveFails { throw DocumentAvailability.unavailable }
				if self.changeDuringLookup { self.account = "other" }
				return self.url
			}, startQuery: { _ in
				self.starts += 1
				return self.starts > 1
			})
		}
	}

	@MainActor private static func checkRecovery(root: URL) async throws {
		let suite = UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let local = DocumentStorage(root: root.appendingPathComponent("Local", isDirectory: true))
		let cloud = DocumentStorage(root: root.appendingPathComponent("Cloud", isDirectory: true), cloud: true)
		try cloud.prepare()
		let folder = try cloud.create("Book", in: cloud.root, folder: true)
		let file = try cloud.create("Chapter", in: folder, folder: false)
		try Data("Original".utf8).write(to: file)
		let style = PresentationStyleFile(name: "Report", style: PresentationStyle())
		try PresentationStyleStorage(root: cloud.root).write(style)
		let css = PortableStylesheet(id: UUID(), name: "Ocean", description: nil, css: "p {color:navy}")
		let styles = StylesheetStorage(root: cloud.root)
		try styles.write(css)
		let settings = AppSettings(defaults: defaults)
		let access = Access(cloud.root)
		defaults.set(true, forKey: "useICloudLibrary")
		defaults.set(true, forKey: "defaultCloudDocuments")
		let store = DocumentStore(storage: local, defaults: defaults, cloudAccess: access.provider)
		store.attachStylesheets(settings.stylesheetLibrary)
		access.account = nil
		await store.restorePreferredLibrary()
		try verify(store.cloudEnabled && store.cloudStorage == nil && store.storageStatus != nil)
		access.account = "first"
		await store.verifyCloudConnection()
		try verify(store.directory == cloud.root)
		guard let synced = settings.cssStylesheets.first, synced.snapshot == css else { throw CheckFailure() }
		settings.defaultStyle = .custom(synced)
		try verify(store.cloudEnabled && store.cloudStorage != nil && store.storageStatus != nil && access.starts == 1)
		store.navigate(.folder(folder))
		store.select(file)
		guard let editor = store.open(file) else { throw CheckFailure() }
		editor.buffer.selection = NSRange(location: 4, length: 0)
		// Exercise the scheduled retry, including the case where the first query failed to start.
		for _ in 0..<60 where access.starts < 2 { try await Task.sleep(for: .milliseconds(50)) }
		try verify(access.starts == 2 && store.storageStatus == nil && store.session(for: file) === editor)
		access.resolveFails = true
		await store.verifyCloudConnection()
		try verify(!editor.cloudDisconnected && store.directory == folder && store.selected == file)
		access.resolveFails = false
		await store.verifyCloudConnection()
		try verify(access.starts == 2 && store.storageStatus == nil)

		editor.buffer.text = "Pending"
		editor.buffer.dirty = true
		editor.changed()
		access.account = "other"
		try verify(!editor.save() && editor.buffer.dirty)
		access.account = nil
		await store.verifyCloudConnection()
		try verify(store.cloudEnabled && defaults.bool(forKey: "useICloudLibrary") && store.cloudStorage == nil)
		try verify(defaults.bool(forKey: "defaultCloudDocuments") && editor.cloudDisconnected && !editor.closed)
		access.account = "other"
		await store.verifyCloudConnection()
		try verify(store.cloudStorage == nil && editor.cloudDisconnected && editor.buffer.dirty)
		try verify(settings.defaultStyle.key == .saved(css.id) && settings.cssStylesheets == [synced])
		let renamed = PortableStylesheet(id: css.id, name: "Deep Ocean", description: nil, css: css.css)
		try styles.write(renamed, replacing: css)
		await settings.stylesheetLibrary.refresh()
		try verify(settings.defaultStyle.name == "Ocean")
		try verify(try String(contentsOf: file, encoding: .utf8) == "Original")
		access.account = "first"
		access.url = root.appendingPathComponent("Other", isDirectory: true)
		await store.verifyCloudConnection()
		try verify(store.cloudStorage == nil && !FileManager.default.fileExists(atPath: access.url.path))
		access.url = cloud.root
		await store.verifyCloudConnection()
		try verify(store.storage.cloud && store.directory == folder && store.selected == file)
		try verify(store.session(for: file) === editor && !editor.cloudDisconnected && editor.buffer.position == 4)
		try verify(store.presentationStyles.root == cloud.root && store.presentationStyles.custom == [style])
		try verify(settings.defaultStyle.name == "Deep Ocean" && settings.cssStylesheets.first?.snapshot == renamed)
		for _ in 0..<60 where editor.buffer.dirty { try await Task.sleep(for: .milliseconds(50)) }
		try verify(!editor.buffer.dirty && editor.buffer.position == 4)
		try verify(try String(contentsOf: file, encoding: .utf8) == "Pending")

		let offline = root.appendingPathComponent("Offline", isDirectory: true)
		try FileManager.default.moveItem(at: cloud.root, to: offline)
		try store.reload()
		await store.verifyCloudConnection()
		try verify(editor.cloudDisconnected && store.cloudEnabled && store.cloudStorage == nil)
		try verify(!FileManager.default.fileExists(atPath: cloud.root.path))
		try FileManager.default.moveItem(at: offline, to: cloud.root)
		try Data("Remote revision".utf8).write(to: file)
		editor.buffer.text = "My edits"
		editor.buffer.dirty = true
		await store.verifyCloudConnection()
		try verify(!editor.save() && editor.buffer.dirty && editor.buffer.currentText == "My edits")
		try verify(try String(contentsOf: file, encoding: .utf8) == "Remote revision")
		access.account = nil
		await store.verifyCloudConnection()
		await store.disableCloud()
		access.account = "first"
		await store.verifyCloudConnection()
		try verify(!store.cloudEnabled && !defaults.bool(forKey: "useICloudLibrary") && store.cloudStorage == nil)
		try verify(editor.cloudDisconnected && !editor.closed && editor.buffer.dirty)
		store.saveCopy(editor)
		try verify(editor.closed && store.documents.count == 1)
		try verify(try String(contentsOf: store.documents[0], encoding: .utf8) == "My edits")

		access.changeDuringLookup = true
		await store.enableCloud()
		try verify(store.cloudStorage == nil && store.cloudEnabled)
		access.changeDuringLookup = false
		access.account = "first"
		await store.verifyCloudConnection()
		try verify(store.cloudStorage != nil && !store.storage.cloud)
		await store.disableCloud()
		try verify(!store.cloudEnabled && store.cloudStorage == nil)
		print("Cloud monitoring retry, account and folder checks, recovery, conflicts, styles and explicit disabling passed")
	}

	@MainActor private static func checkStyleFolders(root: URL) async throws {
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let long = try StyleFilename.destination(for: "../" + String(repeating: "海", count: 150),
			suffix: PortableStylesheet.suffix, in: root)
		try verify(long.lastPathComponent.utf8.count <= 240 && !long.lastPathComponent.hasPrefix("."))
		try verify(long.deletingLastPathComponent().path == root.path)
		let id = UUID().uuidString
		let reserved = try StyleFilename.destination(for: id, suffix: PortableStylesheet.suffix, in: root)
		try verify(reserved.lastPathComponent != id + PortableStylesheet.suffix)
		let source = root.appendingPathComponent("Source.json")
		let occupied = root.appendingPathComponent("Occupied.json")
		try Data("original".utf8).write(to: source)
		try Data("existing".utf8).write(to: occupied)
		do {
			try CoordinatedFileAccess.coordinatedWrite(root) { _, coordinator in
				try StyleFilename.save(Data("new".utf8), to: occupied, replacing: source, coordinator: coordinator)
			}
			throw CheckFailure()
		} catch let error as CocoaError where error.code == .fileWriteFileExists {}
		try verify(try Data(contentsOf: source) == Data("original".utf8))
		try verify(try Data(contentsOf: occupied) == Data("existing".utf8))
		let kinds = [
			("CSS Stylesheets", ".ghostwriter-css", id + ".ghostwriter-css.json"),
			("PowerPoint Styles", ".ghostwriter-styles", id + ".json"),
			("Word Stylesheets", ".large-print-installed", "Evergreen.json")
		]
		for cloud in [false, true] {
			let storage = DocumentStorage(root: root.appendingPathComponent(cloud ? "Remote" : "Local"), cloud: cloud)
			try storage.prepare()
			let book = try storage.create("Book", in: storage.root, folder: true)
			for (name, marker, filename) in kinds {
				let folder = try storage.create(name, in: storage.root, folder: true)
				let nested = try storage.create(name, in: book, folder: true)
				try Data("1".utf8).write(to: nested.appendingPathComponent(marker))
				try verify(try storage.items(in: book).contains(nested))
				try verify(try storage.items(in: storage.root).contains(folder))
				let monitor = ICloudDocumentMonitor()
				let empty = [URL: String]()
				try verify(monitor.updateStructure(other: [folder], css: empty.keys, presentations: empty.keys))
				var arrivals = ["." + filename + ".icloud", filename, "." + marker + ".icloud", marker]
				if name != "Word Stylesheets" {
					let readable = name == "CSS Stylesheets" ? "Ocean.ghostwriter-css.json" : "Berry.ghostwriter-ppt.json"
					arrivals += [readable, "." + readable + ".icloud"]
				}
				for item in arrivals {
					let file = folder.appendingPathComponent(item)
					try Data("1".utf8).write(to: file)
					func changed(_ state: String) -> Bool {
						let css = name == "CSS Stylesheets" ? [file: state] : empty
						let slides = name == "PowerPoint Styles" && item.hasSuffix(".json") ? [file: state] : empty
						return monitor.updateStructure(other: css.isEmpty && slides.isEmpty ? [folder, file] : [folder],
							css: css.keys, presentations: slides.keys)
					}
					try verify(changed("arrived"))
					try verify(!changed("edited"))
					if name == "Word Stylesheets" && item == "." + marker + ".icloud" {
						let choices = try await WordStylesheetLoader.choices(in: storage.root)
						try verify(choices.isEmpty)
						try verify(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [item])
					}
					try verify(try !storage.items(in: storage.root).contains(folder))
					var documents = [URL]()
					let folders = try storage.scan(storage.root, documents: &documents)
					try verify(!folders.contains { $0.id == folder } && documents.isEmpty)
					try FileManager.default.removeItem(at: file)
					try verify(monitor.updateStructure(other: [folder], css: empty.keys, presentations: empty.keys))
					try verify(try storage.items(in: storage.root).contains(folder))
				}
				try Data("1".utf8).write(to: folder.appendingPathComponent(marker))
				let notes = try storage.create("Notes", in: folder, folder: false)
				try verify(try storage.items(in: storage.root).contains(folder))
				try verify(try storage.items(in: folder).contains(notes))
				try FileManager.default.removeItem(at: notes)
			}
		}
	}

	@MainActor static func run(root: URL) async throws {
		try await checkStyleFolders(root: root.appendingPathComponent("Style Visibility"))
		try await checkRecovery(root: root.appendingPathComponent("Recovery", isDirectory: true))
		try await checkOrders(root: root.appendingPathComponent("Sorting"))
		let suite = UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let local = DocumentStorage(root: root.appendingPathComponent("Mac"))
		let cloud = DocumentStorage(root: root.appendingPathComponent("Cloud"), cloud: true)
		try cloud.prepare()
		let store = DocumentStore(storage: local, defaults: defaults)
		let book = try local.create("Book", in: local.root, folder: true)
		let other = try cloud.create("Book", in: cloud.root, folder: true)
		let first = try local.create("Chapter", in: book, folder: false)
		let second = try cloud.create("Chapter", in: other, folder: false)
		let images = book.appendingPathComponent("Chapter-images", isDirectory: true)
		try FileManager.default.createDirectory(at: images, withIntermediateDirectories: false)
		try Data("image".utf8).write(to: images.appendingPathComponent("moon.svg"))
		try DocumentAssetNaming.record(["moon.svg"]).write(to: images.appendingPathComponent(DocumentAssetNaming.marker))
		try Data("Local ![Moon](Chapter-images/moon.svg)".utf8).write(to: first)
		try Data("Cloud chapter".utf8).write(to: second)
		try store.reload()
		guard let writer = store.open(first) else { throw CheckFailure() }
		func titles(_ editor: EditorSession) -> DocumentWindowTitles {
			store.windowTitles(for: editor, among: store.editorSessions.all)
		}
		try verify(titles(writer).editor == "Chapter Editor" && titles(writer).render == "Chapter Render View")
		writer.buffer.selection = NSRange(location: 3, length: 0)
		try verify(writer.save())
		try await store.connectCloud(cloud)
		try verify(store.locations.map(\.root) == [cloud.root, local.root] && store.directory == local.root)
		try verify(store.directories == [cloud.root, other, local.root, book])
		try verify(store.folderName(book) != store.folderName(other))
		guard let reader = store.open(second) else { throw CheckFailure() }
		try verify(titles(writer).editor == "Chapter, On My Mac, Editor")
		try verify(titles(writer).render == "Chapter, On My Mac, Render View")
		try verify(titles(reader).editor == "Chapter, iCloud Drive, Editor")
		try verify(titles(reader).render == "Chapter, iCloud Drive, Render View")
		try verify(writer.title == "Chapter" && reader.title == "Chapter")
		guard let renamed = store.relocate(second, parent: other, name: "Draft") else { throw CheckFailure() }
		try verify(titles(writer).editor == "Chapter Editor" && titles(reader).render == "Draft Render View")
		try verify(store.relocate(renamed, parent: other, name: "Chapter") == second)
		try verify(titles(writer).editor == "Chapter, On My Mac, Editor")
		reader.buffer.selection = NSRange(location: 7, length: 0)
		try verify(reader.save())
		store.setLanguage("es", for: second)
		store.metadata.togglePin(first)
		store.metadata.toggleInclusion(first)
		try verify(writer.details.pinned && !reader.details.pinned && reader.details.language == "es")
		try verify(writer.details.language != "es" && reader.details.included)
		store.navigate(.all)
		try verify(store.visible == [first, second])
		store.navigate(.recents)
		try verify(Set(store.visible) == [first, second])
		await store.setDefaultCloud(true)
		try verify(store.directory == cloud.root && store.sessions.count == 2)
		store.navigate(.folder(book))
		store.setPresentation(.columns)
		try verify(store.columnPath == [local.root, book])
		try verify(store.openParent() && !store.openParent())
		store.navigate(.folder(other))
		try verify(store.columnPath == [cloud.root, other])
		let sources = try await store.compilationSources(for: store.compilationSelection(in: cloud.root))
		try verify(sources.map(\.sourceURL) == [second] && sources.first?.libraryRoot == cloud.root)
		try verify(try store.compilationSelection(in: local.root).includedDocuments.isEmpty)
		let undo = UndoManager()
		undo.groupsByEvent = false
		store.libraryUndoManager = undo
		let board = NSPasteboard.withUniqueName()
		defer { board.releaseGlobally() }
		let clipboard = LibraryClipboard(board: board)
		clipboard.copy([first], from: store)
		try verify(!clipboard.paste(into: other, in: store, moving: true))
		try verify(store.failure != nil && writer.url == first && reader.url == second)
		store.failure = nil
		try verify(clipboard.paste(into: cloud.root, in: store, moving: false))
		let copy = cloud.root.appendingPathComponent("Chapter.md")
		try verify(store.metadata.details(for: copy).pinned && store.open(copy)?.buffer.position == 3)
		try verify(try Data(contentsOf: cloud.root.appendingPathComponent("Chapter-images/moon.svg")) == Data("image".utf8))
		undo.undo()
		try verify(!store.containsItem(copy) && store.containsItem(first))
		undo.redo()
		try verify(store.containsItem(copy))
		undo.undo()
		let discarded = cloud.trash.appendingPathComponent("Chapter.md")
		try verify(store.deleted == [discarded])
		store.purge(discarded)
		try verify(store.deleted.isEmpty)
		clipboard.copy([first], from: store)
		try verify(clipboard.paste(into: cloud.root, in: store, moving: true))
		try verify(writer.url == copy && writer.details.pinned && !writer.details.included)
		try verify(titles(writer).editor == "Chapter, iCloud Drive, Editor")
		try verify(titles(reader).render == "Chapter, iCloud Drive, Book, Render View")
		undo.undo()
		try verify(writer.url == first && writer.buffer.position == 3 && writer.details.pinned)
		undo.redo()
		try verify(writer.url == copy && reader.buffer.position == 7)
		undo.undo()
		try verify(store.moveItem(other, into: local.root) == false)
		store.failure = nil
		try verify(store.moveItem(other, into: book))
		try verify(reader.url == book.appendingPathComponent("Book/Chapter.md") && reader.details.language == "es")
		try verify(titles(writer).editor == "Chapter, On My Mac, Book, Editor")
		try verify(titles(reader).editor == "Chapter, On My Mac, Book / Book, Editor")
		undo.undo()
		try verify(reader.url == second && reader.details.language == "es")
		try verify(store.transfer([first, second], operation: .trash))
		try verify(store.deleted.count == 2 && Set(store.deleted.map { $0.deletingLastPathComponent() }) == [local.trash, cloud.trash])
		undo.undo()
		try verify(store.deleted.isEmpty && store.containsItem(first) && store.containsItem(second))
		undo.redo()
		for file in store.deleted { store.restore(file) }
		try verify(store.deleted.isEmpty && store.containsItem(first) && store.containsItem(second))
		guard let localEditor = store.open(first), let cloudEditor = store.open(second) else { throw CheckFailure() }
		try verify(titles(localEditor).editor == "Chapter, On My Mac, Editor")
		store.finish(cloudEditor)
		try verify(titles(localEditor).editor == "Chapter Editor" && titles(localEditor).render == "Chapter Render View")
		store.finish(localEditor)
		let reopened = DocumentStore(storage: local, defaults: defaults)
		try await reopened.connectCloud(cloud, startup: true)
		try verify(reopened.directory == cloud.root)
		guard let a = reopened.open(first), let b = reopened.open(second) else { throw CheckFailure() }
		try verify(a.buffer.position == 3 && b.buffer.position == 7)
		try verify(a.details.pinned && !b.details.pinned && b.details.language == "es")
		b.sheet = .rename
		await reopened.disableCloud()
		try verify(!a.closed && !b.closed && reopened.cloudStorage != nil)
		b.sheet = nil
		await reopened.disableCloud()
		try verify(!a.closed && b.closed && reopened.locations.count == 1 && reopened.directory == local.root)
		try verify(reopened.documents == [first] && FileManager.default.fileExists(atPath: second.path))
		try await reopened.connectCloud(cloud)
		guard let c = reopened.open(second) else { throw CheckFailure() }
		reopened.detachCloud()
		try verify(c.cloudDisconnected && !a.cloudDisconnected && reopened.visible == [book])
		try verify(c.details.language == "es" && c.save())
		c.buffer.text = "Recovered text"
		c.buffer.dirty = true
		try verify(!c.save())
		reopened.saveCopy(c)
		try verify(c.closed && reopened.documents.count == 2 && !a.closed)
		try verify(try String(contentsOf: second, encoding: .utf8) == "Cloud chapter")
		try await reopened.connectCloud(cloud)
		try verify(reopened.metadata.details(for: second).language == "es")
		try verify(reopened.open(second)?.buffer.position == 7)
		reopened.navigate(.folder(cloud.root))
		reopened.create("New", parent: reopened.directory, folder: false)
		try verify(reopened.selected == cloud.root.appendingPathComponent("New.md"))
		reopened.navigate(.all)
		try verify(reopened.directory == local.root)
		let extra = try reopened.editorSessions.untitled(text: "Saved from a draft")
		try reopened.saveToLibrary(extra, name: "Draft", parent: other)
		try verify(extra.url == other.appendingPathComponent("Draft.md"))
		let input = root.appendingPathComponent("Import.txt")
		try Data("Imported text".utf8).write(to: input)
		let report = try await reopened.importDocuments([input], into: other,
			settings: AppSettings(defaults: defaults), includeImages: true, progress: { _, _ in }, review: { _, _ in nil })
		let imported = other.appendingPathComponent("Import.md")
		try verify(report.imported == [imported] && reopened.selected == imported)
		let drag = reopened.documentDrag
		_ = drag.begin(imported, in: reopened)
		try verify(drag.hover(.folder(local.root)))
		drag.cancel()
		try verify(reopened.containsItem(imported))
		_ = drag.begin(imported, in: reopened)
		try verify(drag.drop(.folder(local.root)))
		try verify(reopened.containsItem(local.root.appendingPathComponent("Import.md")))
		try verify(reopened.transfer([book], operation: .paste(cloud.root)))
		let copied = cloud.root.appendingPathComponent("Book 2/Chapter.md")
		try verify(reopened.containsItem(copied) && reopened.metadata.details(for: copied).pinned)
		try verify(reopened.open(copied)?.buffer.position == 3)
		for index in 0..<12 {
			let owner = index.isMultiple(of: 2) ? local : cloud
			_ = try owner.create("Recent \(index)", in: owner.root, folder: false)
		}
		try reopened.reload()
		reopened.navigate(.recents)
		try verify(reopened.visible.count == 10 && reopened.visible.contains(where: cloud.contains)
			&& reopened.visible.contains(where: local.contains))
		let offline = root.appendingPathComponent("Offline", isDirectory: true)
		try FileManager.default.moveItem(at: cloud.root, to: offline)
		try reopened.reload()
		try verify(reopened.cloudStorage == nil && reopened.containsItem(first) && !a.closed)
		try FileManager.default.moveItem(at: offline, to: cloud.root)
		defaults.removeObject(forKey: "defaultCloudDocuments")
		let legacy = DocumentStore(storage: local, defaults: defaults)
		try await legacy.connectCloud(cloud, startup: true)
		try verify(legacy.directory == cloud.root && legacy.containsItem(first) && legacy.containsItem(second))
		await legacy.setDefaultCloud(false)
		try verify(legacy.directory == cloud.root)
		legacy.navigate(.all)
		try verify(legacy.directory == local.root)
		print("Simultaneous Libraries, same-name documents, defaults, editors, assets, transfers, Undo, Deleted and disconnect passed")
	}
}
