import Foundation

enum LibraryColumnChecks {
	@MainActor static func run(root: URL) throws {
		let suite = "Columns-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let storage = DocumentStorage(root: root)
		try storage.prepare()
		let book = try storage.create("Book", in: storage.root, folder: true)
		let chapter = try storage.create("Chapter", in: book, folder: true)
		let drafts = try ["A", "B", "C"].map { try storage.create($0, in: chapter, folder: false) }
		let archive = try storage.create("Archive", in: chapter, folder: true)
		let store = DocumentStore(storage: storage, defaults: defaults)
		try verify(store.presentation == .list)
		store.navigate(.folder(storage.root))
		store.listExpansion = [book, chapter]
		store.setSelection(Set(drafts.prefix(2)))
		store.setPresentation(.columns)
		try verify(store.columnPath == [storage.root, book, chapter])
		try verify(store.selection == Set(drafts.prefix(2)))
		try verify(store.count(showing: store.visible.count).total == 4)
		store.sort.field = .manual
		store.moveSelection(Array(drafts.prefix(2)), step: .bottom)
		try verify(Array(store.visible.suffix(2)) == Array(drafts.prefix(2)))
		store.setPresentation(.list)
		try verify(store.selection == Set(drafts.prefix(2)) && store.directory == chapter)
		store.setPresentation(.columns)
		try verify(store.openParent() && store.selected == chapter && store.directory == book)
		store.activateItem(chapter)
		try verify(store.selection.isEmpty && store.directory == chapter)
		let drag = store.documentDrag
		let rows = store.visible
		let group = Array(drafts.prefix(2))
		store.selectColumn(chapter, items: group)
		_ = drag.beginColumnDrag(group[0], items: group, in: store)
		let top = drag.columnTarget(parent: chapter, rows: rows, row: 0, above: true)
		try verify(drag.hover(top))
		drag.cancel()
		try verify(store.visible == rows && drag.source == nil)
		_ = drag.beginColumnDrag(group[0], items: group, in: store)
		try verify(drag.drop(top) && Array(store.visible.prefix(2)) == group)
		_ = drag.beginColumnDrag(group[0], items: group, in: store)
		let bottom = drag.columnTarget(parent: chapter, rows: store.visible, row: rows.count, above: true)
		try verify(drag.drop(bottom) && store.visible == rows)
		store.sort.field = .name
		_ = drag.beginColumnDrag(group[0], items: group, in: store)
		let index = store.visible.firstIndex(of: archive)!
		let target = drag.columnTarget(parent: chapter, rows: store.visible, row: index, above: false)
		try verify(drag.hover(target) && drag.drop(target))
		try verify(store.directory == archive && store.selection.count == 2)
		try verify(store.selection.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
		store.navigate(.all)
		try verify(!store.showsColumns && store.visible.count == 3)
		store.navigate(.deleted)
		try verify(!store.showsColumns)
		store.navigate(.folder(chapter))
		try verify(store.showsColumns && store.columnPath.last == chapter)
		store.setPresentation(.list)
		store.listExpansion.insert(archive)
		let moved = store.children(in: archive)
		store.sort.field = .manual
		store.setSelection(Set(moved + [drafts[2]]))
		try verify(store.selection.count == 3)
		store.setPresentation(.columns)
		try verify(store.selection == [drafts[2]] && store.directory == chapter)
		try verify(store.count(showing: store.visible.count).total == 2)
		store.selectColumn(archive, items: moved)
		try verify(store.directory == archive && store.selection == Set(moved))
		_ = drag.beginColumnDrag(archive, items: [archive], in: store)
		try verify(!drag.drop(.folder(archive)) && drag.source == nil)
		try verify(store.children(in: archive) == moved)
		store.setPresentation(.list)
		try verify(store.selection == Set(moved))
		print("Column navigation, selection, view switching, cancellation, group reordering and folder moves passed")
	}
}
