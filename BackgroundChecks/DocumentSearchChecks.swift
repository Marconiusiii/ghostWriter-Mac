import Foundation

enum DocumentSearchChecks {
	@MainActor static func run(root: URL) async throws {
		let name = "DocumentSearch-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: name)!
		defer { defaults.removePersistentDomain(forName: name) }
		let storage = DocumentStorage(root: root.appendingPathComponent("Sea Journals", isDirectory: true))
		try storage.prepare()
		let folder = try storage.create("South", in: storage.root, folder: true)
		let sea = try storage.create("Café", in: folder, folder: false)
		let hills = try storage.create("Hills", in: storage.root, folder: false)
		try "# Sunset\n\nA lighthouse on the rocks.".write(to: sea, atomically: true, encoding: .utf8)
		try "A hawk in the valley.".write(to: hills, atomically: true, encoding: .utf8)
		let store = DocumentStore(storage: storage, defaults: defaults)
		store.navigate(.all)
		try verify(store.count(showing: store.visible.count).summary == "2 documents")
		store.search = "cafe"
		await store.waitForSearch()
		try verify(store.visible == [sea])
		store.search = "hawk"
		store.search = "   LIGHTHOUSE\n"
		await store.waitForSearch()
		try verify(store.visible == [sea])
		let single = store.count(showing: store.visible.count)
		try verify(single.summary == "Showing 1 of 2 documents" && single.announcement == "Showing 1 item.")
		store.navigate(.folder(folder))
		try verify(store.query.isEmpty && store.count(showing: store.visible.count).summary == "1 document")
		store.search = "hawk"
		await store.waitForSearch()
		try verify(store.visible.isEmpty && store.count(showing: 0).announcement == "Showing 0 items.")
		store.search = "rocks"
		store.search = "  "
		await store.waitForSearch()
		try verify(store.visible == [sea] && !store.searching)
		store.navigate(.folder(storage.root))
		try verify(store.count(showing: store.visible.count).summary == "1 folder, 1 document")
		store.listExpansion.insert(folder)
		try verify(store.count(showing: store.visible.count).summary == "1 folder, 2 documents")
		store.search = "south"
		await store.waitForSearch()
		try verify(store.visible == [folder] && store.count(showing: 1).summary == "Showing 1 of 2 items")
		store.search = "lighthouse"
		await store.waitForSearch()
		try verify(store.visible.isEmpty)
		store.search = "hawk"
		await store.waitForSearch()
		try verify(store.visible == [hills])
		let remote = DocumentSearchIndex.Source(url: sea, modified: nil, size: nil, local: false)
		let (_, skipped) = try await DocumentSearchIndex().search("lighthouse", in: [remote])
		let (_, named) = try await DocumentSearchIndex().search("Café", in: [remote])
		try verify(skipped.isEmpty && named == [sea])
		print("Title and content search, cancellation, folder counts and offline name matching passed")
	}
}
