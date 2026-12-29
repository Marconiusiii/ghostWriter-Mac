import Foundation

enum DocumentSortChecks {
	@MainActor static func run(root: URL) throws {
		let name = "DocumentSort-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: name)!
		defer { defaults.removePersistentDomain(forName: name) }
		let storage = DocumentStorage(root: root.appendingPathComponent("Chapters", isDirectory: true))
		try storage.prepare()
		let drafts = try storage.create("Drafts", in: storage.root, folder: true)
		let first = try storage.create("Chapter 2", in: drafts, folder: false)
		let last = try storage.create("Chapter 10", in: drafts, folder: false)
		let store = DocumentStore(storage: storage, defaults: defaults)
		store.navigate(.all)
		let early = Date(timeIntervalSince1970: 1600000000)
		let late = early.addingTimeInterval(3600)
		let files = [Document(url: first, created: early, modified: late),
					Document(url: last, created: late, modified: early)]
		try verify(store.sort.field == .modified && store.sort.direction == .descending)
		try verify(store.sort.sorted(files, metadata: store.metadata) == [first, last])
		store.sort.field = .created
		try verify(store.sort.sorted(files, metadata: store.metadata) == [last, first])
		store.sort = DocumentSort(field: .name, direction: .ascending)
		try verify(store.visible == [first, last])
		store.metadata.togglePin(last)
		try verify(store.visible == [last, first])
		store.metadata.togglePin(last)
		try verify(store.visible == [first, last])
		store.sort.direction = .descending
		try verify(store.visible == [last, first])
		store.sort.direction = .ascending
		store.metadata.recordOpened(first, at: early)
		store.metadata.recordOpened(last, at: late)
		store.navigate(.folder(drafts))
		store.sort.field = .lastOpened
		try verify(store.visible == [last, first])
		store.metadata.recordOpened(first, at: late.addingTimeInterval(1))
		try verify(store.visible == [first, last])
		store.sort.field = .manual
		store.move(last, step: .up)
		try verify(store.visible == [last, first])
		store.metadata.togglePin(first)
		store.move(first, step: .down)
		try verify(store.visible == [first, last])
		store.metadata.togglePin(first)
		store.relocate(drafts, parent: storage.root, name: "Book")
		let reopened = DocumentStore(storage: storage, defaults: defaults)
		reopened.navigate(.all)
		try verify(reopened.sort.field == .name && reopened.sort.direction == .ascending)
		reopened.navigate(.folder(store.directory))
		try verify(reopened.sort.field == .manual && reopened.visible.map(\.libraryTitle) == ["Chapter 10", "Chapter 2"])
		print("Name, date, last opened and manual sorting, pins and folder persistence passed")
	}
}
