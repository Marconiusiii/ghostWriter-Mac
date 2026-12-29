import Foundation

enum CompilationSourceChecks {
	@MainActor static func run(root: URL) async throws {
		let suite = "CompilationSources-" + UUID().uuidString
		guard let defaults = UserDefaults(suiteName: suite) else { throw CheckFailure() }
		defer { defaults.removePersistentDomain(forName: suite) }
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let book = try storage.create("Book", in: storage.root, folder: true)
		let first = try storage.create("A", in: book, folder: true)
		let second = try storage.create("B", in: book, folder: true)
		let a = try storage.create("Chapter", in: first, folder: false)
		let b = try storage.create("Chapter", in: second, folder: false)
		let omitted = try storage.create("Skipped", in: first, folder: false)
		let outside = try storage.create("Other", in: storage.root, folder: false)
		let files = FileManager.default
		let markdown = "![Cover](images/cover.png)\n[Notes](notes%20file.pdf#page=2)"
		for folder in [first, second] {
			let images = folder.appendingPathComponent("images", isDirectory: true)
			try files.createDirectory(at: images, withIntermediateDirectories: false)
			let bytes = Data(folder.lastPathComponent.utf8)
			try bytes.write(to: images.appendingPathComponent("cover.png"))
			try bytes.write(to: folder.appendingPathComponent("notes file.pdf"))
		}
		let saved = Data("Saved text".utf8)
		try saved.write(to: a)
		try Data(markdown.utf8).write(to: b)
		try Data([0xff]).write(to: omitted)
		let store = DocumentStore(storage: storage, defaults: defaults)
		store.metadata.toggleInclusion(omitted)
		store.setLanguage("de-CH", for: a)
		store.setLanguage("es-MX", for: b)
		guard let editor = store.open(a) else { throw CheckFailure() }
		let live = "# Entwurf\n\n" + markdown
		editor.buffer.readText = { live }
		editor.buffer.dirty = true
		let details = store.metadata.details(for: a)
		let original = try store.compilationSelection(in: book)
		var selection = original
		selection.move(second, to: .top)
		try verify(selection.includedDocuments == [b, a])
		var paths = [String]()
		let sources = try await store.compilationSources(for: selection) { index, total, path in
			paths.append("\(index)/\(total) \(path)")
			if index == 0 { editor.buffer.readText = { "Later edit" } }
		}
		try verify(paths == ["0/2 B/Chapter.md", "1/2 A/Chapter.md"])
		try verify(sources.map(\.sourceURL) == [b, a])
		try verify(sources.map(\.sourceDirectory) == [second, first])
		try verify(sources.map(\.title) == ["Chapter", "Chapter"])
		try verify(sources.map(\.language) == ["es-MX", "de-CH"])
		try verify(sources.map(\.markdown) == [markdown, live])
		for source in sources {
			for link in ["images/cover.png", "notes%20file.pdf#page=2"] {
				let url = try source.relativeResource(link)
				try verify(try Data(contentsOf: url) == Data(source.sourceDirectory.lastPathComponent.utf8))
			}
			do {
				_ = try source.relativeResource("../../../outside.txt")
				throw CheckFailure()
			} catch ProjectResourceResolver.Failure.outsideProject {}
		}
		var excluded = selection
		excluded.items[0].isIncluded = false
		let next = try await store.compilationSources(for: excluded)
		try verify(next.map(\.markdown) == ["Later edit"])
		excluded.items[1].isIncluded = false
		do {
			_ = try await store.compilationSources(for: excluded)
			throw CheckFailure()
		} catch CompilationSourceError.empty {}
		var invalid = selection
		invalid.items.append(CompilationItem(id: outside, isIncluded: true))
		do {
			_ = try await store.compilationSources(for: invalid)
			throw CheckFailure()
		} catch CompilationSourceError.unreadable {}

		let task = Task {
			try await store.compilationSources(for: selection) { index, _, _ in
				if index == 1 { withUnsafeCurrentTask { $0?.cancel() } }
			}
		}
		do {
			_ = try await task.value
			throw CheckFailure()
		} catch is CancellationError {}
		editor.buffer.readText = { live }
		let moved = second.appendingPathComponent("unavailable.tmp")
		try files.moveItem(at: b, to: moved)
		for attempt in 0...1 {
			do {
				_ = try await store.compilationSources(for: selection)
				throw CheckFailure()
			} catch CompilationSourceError.unreadable(let path, let cause) {
				try verify(path == "B/Chapter.md")
				if attempt == 1 { try verify((cause as? CocoaError)?.code == .fileReadInapplicableStringEncoding) }
			}
			if attempt == 0 { try Data([0xff]).write(to: b) }
		}
		try Data(contentsOf: moved).write(to: b)
		let recovered = try await store.compilationSources(for: selection)
		try verify(recovered == sources)
		try verify(try store.compilationSelection(in: book) == original)
		try verify(store.metadata.details(for: a) == details && editor.buffer.dirty)
		try verify(try Data(contentsOf: a) == saved)
		try verify(try Data(contentsOf: b) == Data(markdown.utf8))
		print("Compilation source order, editor snapshots, languages, relative resources, failures and cancellation passed")
	}
}
