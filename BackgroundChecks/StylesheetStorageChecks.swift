import Foundation

enum StylesheetStorageChecks {
	typealias Entry = PortableStylesheet

	static func run(root: URL) async throws {
		let files = FileManager.default
		let source = DocumentStorage(root: root.appendingPathComponent("Local", isDirectory: true))
		let destination = DocumentStorage(root: root.appendingPathComponent("Cloud", isDirectory: true), cloud: true)
		try source.prepare()
		try destination.prepare()
		let local = StylesheetStorage(root: source.root)
		let cloud = StylesheetStorage(root: destination.root)
		let css = "p { color: #23433a } @media (prefers-color-scheme: dark) { p { color: ivory } }"
		let original = Entry(id: UUID(), name: "Moss", description: "Soft greens", css: css)
		let revised = Entry(id: original.id, name: "Forest", description: "Evergreen", css: "body { color: green }")
		let other = Entry(id: UUID(), name: "Dusk", description: nil, css: "h1 { color: purple }")
		let duplicate = Entry(id: UUID(), name: "  moss ", description: nil, css: css)
		try verify(try local.load().entries.isEmpty && !files.fileExists(atPath: local.folder.path))
		try local.write(original)
		try verify(StylesheetStorage.managed(local.folder))
		try verify(try source.items(in: source.root).isEmpty)
		do {
			try local.write(duplicate)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.duplicate {}
		try local.write(revised, replacing: original)
		do {
			try local.delete(original)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.changed {}
		do {
			try local.write(original, replacing: original)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.changed {}
		try verify(try local.load().entries == [revised])

		let migration = DocumentMigration(source: source.root, destination: destination.root, folderName: "Archive")
		try verify(try migration.copy().paths.isEmpty)
		try verify(try cloud.load().entries == [revised] && destination.items(in: destination.root).isEmpty)
		try local.write(other)
		let document = try source.create("Chapter", in: source.root, folder: false)
		let copy = try migration.copy()
		try verify(copy.paths == [document.lastPathComponent])
		try verify(try destination.items(in: copy.folder).map(\.lastPathComponent) == copy.paths)
		try verify(try cloud.load().entries.count == 2)
		try cloud.merge([other, revised])
		try verify(try cloud.load().entries.count == 2)
		do {
			try cloud.merge([duplicate, original])
			throw CheckFailure()
		} catch StylesheetStorage.Failure.changed {}
		try verify(try cloud.load().entries.count == 2)

		let file = cloud.folder.appendingPathComponent(revised.filename)
		let placeholder = cloud.folder.appendingPathComponent("." + revised.filename + ".icloud")
		try files.moveItem(at: file, to: placeholder)
		let pending = try cloud.load()
		try verify(pending.problem != nil && pending.entries == [other])
		do {
			try cloud.write(revised)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.unavailable {}
		try verify(!files.fileExists(atPath: file.path))
		try files.moveItem(at: placeholder, to: file)
		try verify(try cloud.load().problem == nil)
		let valid = try revised.encoded()
		let json = String(decoding: valid, as: UTF8.self)
		for bad in ["{", json.replacingOccurrences(of: "\"version\":1", with: "\"version\":2"),
			json.replacingOccurrences(of: revised.css, with: "@import 'local.css';"),
			json.replacingOccurrences(of: revised.css, with: "</style>"),
			json.replacingOccurrences(of: revised.id.uuidString, with: UUID().uuidString)] {
			try Data(bad.utf8).write(to: file, options: .atomic)
			let partial = try cloud.load()
			try verify(partial.problem != nil && partial.entries == [other])
		}
		try valid.write(to: file, options: .atomic)
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			try cloud.delete(revised)
		}
		do {
			try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}
		try verify(try cloud.load().entries.contains(revised))
		try cloud.delete(revised)
		try verify(try cloud.load().entries == [other] && local.load().entries.contains(revised))

		let arriving = StylesheetStorage(root: root.appendingPathComponent("Arriving", isDirectory: true))
		try files.createDirectory(at: arriving.folder, withIntermediateDirectories: true)
		try valid.write(to: arriving.folder.appendingPathComponent(revised.filename))
		try verify(StylesheetStorage.managed(arriving.folder))
		try verify(try arriving.load().entries == [revised])

		let legacy = arriving.folder.appendingPathComponent(revised.filename)
		let named = arriving.folder.appendingPathComponent("Verde suave.ghostwriter-css.json")
		try files.moveItem(at: legacy, to: named)
		try verify(try arriving.load().entries == [revised])
		try files.copyItem(at: named, to: legacy)
		let conflict = try arriving.load()
		try verify(conflict.entries.isEmpty && conflict.problem != nil)
		do {
			try arriving.delete(revised)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.invalid {}
		try files.removeItem(at: legacy)
		try arriving.write(original, replacing: revised)
		try verify(!files.fileExists(atPath: legacy.path) && files.fileExists(atPath: named.path))
		try verify(try arriving.load().entries == [original])
		try arriving.delete(original)
		try verify(!files.fileExists(atPath: named.path))

		let personal = StylesheetStorage(root: root)
		let waiting = root.appendingPathComponent("." + StylesheetStorage.folderName + ".icloud")
		try Data().write(to: waiting)
		do {
			try personal.write(original)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.unavailable {}
		try verify(!files.fileExists(atPath: personal.folder.path))
		try files.removeItem(at: waiting)
		try files.createDirectory(at: personal.folder, withIntermediateDirectories: false)
		try verify(!StylesheetStorage.managed(personal.folder))
		try Data().write(to: personal.folder.appendingPathComponent(UUID().uuidString + ".json"))
		try verify(!StylesheetStorage.managed(personal.folder))
		let note = personal.folder.appendingPathComponent("Research.md")
		try Data("Private draft".utf8).write(to: note)
		try verify(!StylesheetStorage.managed(personal.folder))
		do {
			try personal.write(original)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.collision {}
		try verify(try String(contentsOf: note, encoding: .utf8) == "Private draft")
		let link = local.folder.appendingPathComponent(UUID().uuidString + Entry.suffix)
		try files.createSymbolicLink(at: link, withDestinationURL: note)
		try verify(!StylesheetStorage.managed(local.folder))
		do {
			try local.delete(revised)
			throw CheckFailure()
		} catch StylesheetStorage.Failure.collision {}
		print("Portable CSS identity, conflict protection, migration, interrupted downloads and Library isolation passed")
	}
}
