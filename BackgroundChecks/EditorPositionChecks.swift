import Foundation

enum EditorPositionChecks {
    @MainActor static func run(storage: DocumentStorage, defaults: UserDefaults) throws {
        let store = DocumentStore(storage: storage, defaults: defaults)
        store.create("Field notes", parent: storage.root, folder: true)
        let folder = store.directory
        store.create("Observations", parent: folder, folder: false)
        let prefix = "Cafe\u{301} in 東京 👩🏽‍💻\n"
        let fullText = prefix + "The first tram arrives at sunrise."
        let first = store.selected!
        store.buffer!.text = fullText
        store.buffer!.dirty = true
        store.buffer!.selection = NSRange(location: prefix.utf16.count, length: 0)
        store.create("Schedule", parent: folder, folder: false)
        store.select(first)
        try verify(store.buffer?.selection.location == prefix.utf16.count)
        store.relocate(folder, parent: storage.root, name: "Journal")
        try verify(store.buffer?.url.deletingLastPathComponent().lastPathComponent == "Journal")
        store.select(nil)
        store.select(store.documents.first { $0.libraryTitle == "Observations" })
        try verify(store.buffer?.position == prefix.count)
        try verify(store.save())
        let reopened = DocumentStore(storage: storage, defaults: defaults)
        try verify(reopened.buffer?.text == fullText && reopened.buffer?.position == prefix.count)
        let entry = reopened.selected!
        reopened.discard(entry)
        reopened.restore(reopened.deleted[0])
        try verify(reopened.buffer?.position == prefix.count)
        let newer = "A revision made outside the editor."
        try newer.write(to: entry, atomically: true, encoding: .utf8)
        reopened.buffer!.text = "Unpublished notes."
        reopened.buffer!.dirty = true
        reopened.select(nil)
        let disk = try String(contentsOf: entry, encoding: .utf8)
        try verify(reopened.selected == entry && reopened.failure != nil && disk == newer)
        try verify(reopened.canSaveCopy)
        reopened.saveCopy()
        let recovered = try String(contentsOf: reopened.selected!, encoding: .utf8)
        let original = try String(contentsOf: entry, encoding: .utf8)
        try verify(reopened.failure == nil && !reopened.canSaveCopy)
        try verify(recovered == "Unpublished notes." && original == newer)
        print("Unicode cursor restoration, relaunch, folder rename and conflicting saves passed")
    }
}
