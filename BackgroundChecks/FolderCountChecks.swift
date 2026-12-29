import Foundation

enum FolderCountChecks {
	@MainActor static func run(root: URL) async throws {
		let suite = "FolderCount-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let book = try storage.create("Book", in: root, folder: true)
		let chapter = try storage.create("Chapter", in: book, folder: true)
		let empty = try storage.create("Empty", in: root, folder: true)
		let title = try storage.create("Title", in: book, folder: false)
		let nested = try storage.create("Notes", in: chapter, folder: false)
		let omitted = try storage.create("Skipped", in: chapter, folder: false)
		let broken = try storage.create("Unreadable", in: chapter, folder: false)
		try Data("Old title".utf8).write(to: title)
		try Data("Two words.".utf8).write(to: nested)
		try Data("Must be excluded.".utf8).write(to: omitted)
		try Data([0xff]).write(to: broken)
		let store = DocumentStore(storage: storage, defaults: defaults)
		for mode in [LibraryPresentation.list, .columns] {
			store.navigate(.folder(store.root))
			store.setPresentation(mode)
			store.select(nil)
			try verify(store.wordCountSheet?.id == LibrarySheet.folderCount(store.root).id)
			store.select(book)
			try verify(store.wordCountSheet?.id == LibrarySheet.folderCount(book).id)
			store.activateItem(book)
			try verify(store.wordCountSheet?.id == LibrarySheet.folderCount(book).id)
			store.select(title)
			try verify(store.wordCountSheet?.id == LibrarySheet.wordCount(title).id)
			store.select(chapter)
			try verify(store.wordCountSheet?.id == LibrarySheet.folderCount(chapter).id)
			store.setSelection([chapter, title])
			try verify(store.wordCountSheet == nil)
		}
		for location in [Location.all, .recents, .deleted] {
			store.navigate(location)
			store.select(nil)
			try verify(store.wordCountSheet == nil)
			if location != .deleted {
				store.select(title)
				try verify(store.wordCountSheet?.id == LibrarySheet.wordCount(title).id)
			}
		}
		store.navigate(.folder(store.root))
		store.setPresentation(.list)
		let quiet: (Int, Int, String) -> Void = { _, _, _ in }
		let blank = try await store.countFolder(empty, progress: quiet)
		try verify(blank.attempted == 0 && blank.text == FolderTextCount())
		store.metadata.toggleInclusion(omitted)
		store.metadata.toggleInclusion(chapter)
		guard let session = store.open(title) else { throw CheckFailure() }
		let live = "# My book 👻\n"
		session.buffer.readText = { live }
		session.buffer.dirty = true
		store.search = "Nothing matches"
		let parent = try await store.countFolder(book, progress: quiet)
		try verify(parent.counted == 1 && parent.text == (try FolderTextCount.count(live)))
		try verify(try Data(contentsOf: title) == Data("Old title".utf8))
		var steps: [Int] = []
		let partial = try await store.countFolder(chapter) { done, total, _ in steps.append(total - done) }
		try verify(steps == [2, 1] && partial.counted == 1 && partial.text.words == 2)
		try verify(partial.failures.count == 1 && partial.failures[0].contains("Unreadable.md"))
		store.metadata.toggleInclusion(chapter)
		let combined = try await store.countFolder(root, progress: quiet)
		try verify(combined.failures.first?.hasPrefix("Book/Chapter/Unreadable.md") == true)
		try Data("Fixed.".utf8).write(to: broken)
		let task = Task {
			try await store.countFolder(book) { _, _, _ in
				withUnsafeCurrentTask { $0?.cancel() }
			}
		}
		do {
			_ = try await task.value
			throw CheckFailure()
		} catch is CancellationError {}
		let recovered = try await store.countFolder(book, progress: quiet)
		try verify(recovered.counted == 3 && recovered.failures.isEmpty)
		try verify(recovered.text.words == 7 && recovered.text.characters == live.count + "Two words.Fixed.".count)
		try verify(recovered.text.sentences == parent.text.sentences + 2)
		print("Folder statistics, exclusions, unsaved text, progress, cancellation, partial results and recovery passed")
	}
}
