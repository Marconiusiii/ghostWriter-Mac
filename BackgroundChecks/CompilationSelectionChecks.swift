import Foundation

enum CompilationSelectionChecks {
	@MainActor static func run(root: URL) async throws {
		let suite = "CompilationSelection-" + UUID().uuidString
		guard let defaults = UserDefaults(suiteName: suite) else { throw CheckFailure() }
		defer { defaults.removePersistentDomain(forName: suite) }
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let book = try storage.create("Book", in: storage.root, folder: true)
		let outside = try storage.create("Book notes", in: storage.root, folder: false)
		let introduction = try storage.create("Introduction", in: book, folder: false)
		let appendix = try storage.create("Appendix", in: book, folder: false)
		let section = try storage.create("Chapters", in: book, folder: true)
		let empty = try storage.create("Empty", in: book, folder: true)
		let two = try storage.create("Chapter 2", in: section, folder: false)
		let ten = try storage.create("Chapter 10", in: section, folder: false)
		let nested = try storage.create("Chapter 3", in: section, folder: true)
		let three = try storage.create("Chapter 3", in: nested, folder: false)
		let notes = try storage.create("Notes", in: nested, folder: false)
		let discarded = try storage.create("Discarded", in: storage.trash, folder: false)
		let store = DocumentStore(storage: storage, defaults: defaults)
		try verify(store.deleted.contains(discarded))
		let metadata = store.metadata
		metadata.togglePin(appendix)
		metadata.togglePin(ten)
		metadata.toggleInclusion(section)
		metadata.toggleInclusion(notes)
		metadata.toggleInclusion(book)
		let saved = DocumentSort(field: .name, direction: .descending, manualOrder:
			[introduction, section, appendix, section, discarded].map(metadata.key))
		metadata.setSort(saved, for: book)
		metadata.setSort(DocumentSort(field: .manual, manualOrder: [metadata.key(ten)]), for: nil)
		store.navigate(.folder(book))
		try verify(store.visible.first == appendix)
		store.search = "No match"
		await store.waitForSearch()
		try verify(store.visible.isEmpty)

		let original = try store.compilationSelection(in: book)
		try verify(original.items.map(\.id) == [introduction, section, appendix, empty])
		try verify(original.includedDocuments == [introduction, appendix])
		try verify(original.items.last?.children?.items.isEmpty == true)
		try verify(try store.compilationSelection(in: storage.root).includedDocuments == [outside])
		let chapters = try store.compilationSelection(in: section)
		try verify(chapters.items.map(\.id) == [two, nested, ten])
		try verify(chapters.includedDocuments == [two, three, ten])
		try verify(original.items[1].children == chapters)

		store.presentCompilation(in: book)
		guard case .compilation(var sheet) = store.sheet else { throw CheckFailure() }
		try verify(sheet == original && sheet.hasReorderableContents)
		try verify(sheet.items.last?.children?.hasReorderableContents == false)
		try verify(sheet.placement(for: two, step: .up) == nil)
		try verify(sheet.placement(for: two, step: .down) == .below(nested))
		try verify(sheet.placement(for: ten, step: .bottom) == nil)
		try verify(sheet.placement(for: outside, step: .top) == nil)
		try verify(sheet.move(notes, step: .top) == .top)
		try verify(sheet.items[1].children?.items[1].children?.items.first?.isIncluded == false)
		try verify(sheet.includedDocuments == original.includedDocuments)
		try verify(sheet.move(notes, step: .bottom) == .bottom)
		try verify(sheet == original)
		sheet.items[1].isIncluded = true
		try verify(sheet.move(two, step: .up) == nil)
		try verify(sheet.move(two, step: .down) == .below(nested))
		try verify(sheet.move(two, step: .up) == .above(nested))
		try verify(sheet.move(two, step: .bottom) == .bottom)
		try verify(sheet.move(two, step: .top) == .top)
		try verify(sheet.move(ten, step: .down) == nil)
		try verify(sheet.move(from: IndexSet(integer: 1), to: 3) == .below(appendix))
		try verify(sheet.includedDocuments == [introduction, appendix, two, three, ten])
		try verify(sheet.move(from: IndexSet(integer: 2), to: 0) == .above(introduction))
		try verify(sheet.includedDocuments == [two, three, ten, introduction, appendix])
		try verify(sheet.move(from: IndexSet(integer: 0), to: 1) == nil)
		try verify(sheet.move(from: IndexSet(integer: 0), to: 10) == nil)
		try verify(sheet.move(from: IndexSet([0, 1]), to: 3) == nil)
		store.sheet = nil
		store.sheetDismissed()
		store.presentCompilation(in: book)
		guard case .compilation(let fresh) = store.sheet else { throw CheckFailure() }
		try verify(fresh == original)
		store.sheet = nil
		store.sheetDismissed()

		var selection = original
		selection.items[1].isIncluded = true
		try verify(selection.includedDocuments == [introduction, two, three, ten, appendix])
		selection.items[1].children?.items[0].isIncluded = false
		selection.items[1].isIncluded = false
		try verify(selection.includedDocuments == original.includedDocuments)
		selection.items[1].isIncluded = true
		try verify(selection.includedDocuments == [introduction, three, ten, appendix])
		try verify(selection.items[1].children?.move(ten, to: .above(nested)) == true)
		try verify(selection.move(section, to: .top))
		try verify(selection.includedDocuments == [ten, three, introduction, appendix])
		try verify(selection.move(section, to: .below(appendix)))
		try verify(selection.includedDocuments == [introduction, appendix, ten, three])
		try verify(selection.move(introduction, to: .bottom))
		try verify(selection.includedDocuments == [appendix, ten, three, introduction])

		let before = selection
		try verify(!selection.move(introduction, to: .bottom))
		try verify(!selection.move(appendix, to: .above(appendix)))
		try verify(!selection.move(ten, to: .top))
		try verify(!selection.move(appendix, to: .below(outside)))
		try verify(!selection.move(appendix, to: .folder(section)))
		try verify(before == selection)
		for index in selection.items.indices { selection.items[index].isIncluded = false }
		try verify(selection.includedDocuments.isEmpty)

		for invalid in [storage.trash, outside, root.deletingLastPathComponent()] {
			do {
				_ = try store.compilationSelection(in: invalid)
				throw CheckFailure()
			} catch LibraryError.invalidLocation {}
		}
		try verify(store.query == "No match" && store.location == .folder(book))
		try verify(store.sort == saved && metadata.details(for: appendix).pinned)
		try verify(try store.compilationSelection(in: book) == original)
		let reopened = DocumentStore(storage: storage, defaults: defaults)
		try verify(try reopened.compilationSelection(in: book) == original)
		try verify(reopened.metadata.sort(for: book) == saved)
		try verify(!reopened.metadata.details(for: book).included)
		try verify(!reopened.metadata.details(for: notes).included)
		for mode in [LibraryPresentation.list, .columns] {
			store.navigate(.folder(book))
			store.search = ""
			await store.waitForSearch()
			store.setPresentation(mode)
			store.select(nil)
			try verify(store.exportTarget(focus: nil) == book)
			store.select(introduction)
			try verify(store.exportTarget(focus: nil) == introduction)
			try verify(store.exportTarget(focus: .sidebar(.folder(book))) == book)
			try verify(store.exportTarget(focus: .sidebar(.folder(storage.root))) == storage.root)
			try verify(store.exportTarget(focus: .sidebar(.all)) == nil)
			try verify(store.exportTarget(focus: .row(section)) == section)
			try verify(store.exportTarget(focus: .row(discarded)) == introduction)
			store.presentExport(focus: nil)
			guard case .export(let document) = store.sheet, document == introduction else { throw CheckFailure() }
			try verify(store.exportTarget(focus: nil) == nil)
			store.sheet = nil
			store.sheetDismissed()
			store.select(section)
			store.presentExport(focus: nil)
			guard case .compilation(let result) = store.sheet, result == chapters else { throw CheckFailure() }
			store.sheet = nil
			store.sheetDismissed()
			store.setSelection([section, introduction])
			try verify(store.exportTarget(focus: nil) == nil)
			try verify(store.exportTarget(focus: .row(section)) == nil)
			store.navigate(.deleted)
			try verify(store.exportTarget(focus: nil) == nil)
		}
		print("Compilation scope, mixed ordering, nested exclusions, temporary moves and Library isolation passed")
	}
}
