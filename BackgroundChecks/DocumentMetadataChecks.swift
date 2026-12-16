import Foundation

enum DocumentMetadataChecks {
    @MainActor static func run(root: URL) throws {
        let name = "LibraryDetails-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        let settings = AppSettings(defaults: defaults)
        let all = Set(FileListField.allCases)
        try verify(settings.fileListFields == all)
        for field in all {
            settings.setFileListField(field, visible: false)
            try verify(AppSettings(defaults: defaults).fileListFields == all.subtracting([field]))
            settings.setFileListField(field, visible: true)
        }

        let storage = DocumentStorage(root: root.appendingPathComponent("Field Notes", isDirectory: true))
        let store = DocumentStore(storage: storage, defaults: defaults)
        store.create("Arrival", parent: store.root, folder: false)
        store.create("Winter walk", parent: store.root, folder: false)
        guard let url = store.selected else { throw CheckFailure() }
        try verify(store.visible.contains(url) && store.metadata.details(for: url).lastOpened == nil)
        let source = "# Winter walk\n\nFresh snow at the river's edge."
        try source.write(to: url, atomically: true, encoding: .utf8)
        guard let session = store.open(url) else { throw CheckFailure() }
        store.refreshOpenDocuments()
        store.metadata.setStyle(.standard, for: url)
        store.metadata.togglePin(url)
        store.metadata.toggleInclusion(url)
        let details = store.metadata.details(for: url)
        try verify(details.style == .standard)
        try verify(details.pinned && !details.included && store.visible.first == url)
        try verify(details.pinAction == "Unpin" && details.compilationAction == "Include in Compilations")
        let reopened = DocumentStore(storage: storage, defaults: defaults)
        try verify(reopened.metadata.details(for: url) == details && reopened.visible.first == url)
        var file = store.document(for: url)
        guard let created = file.created, let modified = file.modified, let opened = details.lastOpened,
              let bytes = file.byteCount else { throw CheckFailure() }
        try verify(bytes == source.utf8.count)
        file.sync = .iCloudState(downloadingStatus: nil, isDownloading: true,
                                 percentDownloaded: 65, errorDescription: nil)
        let row = DocumentRowPresentation(document: file, details: details, folder: "Field Notes", fields: all)
        let expected = ["Pinned", "Winter walk", "modified \(DateFormatting.spoken(modified))",
                        "created \(DateFormatting.spoken(created))", "Excluded from Compilations",
                        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file),
                        DocumentLanguage.localizedName(for: details.language),
                        "last opened \(DateFormatting.spoken(opened))", "Field Notes", "Downloading, 65 percent"]
        try verify(row.accessibilityLabel == expected.joined(separator: ", "), row.accessibilityLabel)
        let minimal = DocumentRowPresentation(document: file, details: details, folder: "Field Notes", fields: [])
        try verify(minimal.accessibilityLabel == "Winter walk" && minimal.detail.isEmpty && !minimal.pinned)
        let unavailable = DocumentRowPresentation(document: Document(url: url), details: DocumentDetails(),
                                                  folder: nil, fields: [.opened, .cloud, .folder, .size])
        try verify(unavailable.accessibilityLabel == "Winter walk")

        store.finish(session)
        store.create("Drafts", parent: store.root, folder: true)
        let folder = store.directory
        store.relocate(url, parent: folder, name: "River walk")
        store.relocate(folder, parent: store.root, name: "Nature")
        guard let moved = store.selected else { throw CheckFailure() }
        try verify(store.metadata.details(for: moved) == details && store.metadata.details(for: url) == DocumentDetails())
        store.discard(moved)
        guard let trash = store.deleted.first else { throw CheckFailure() }
        try verify(store.metadata.details(for: trash) == details)
        store.restore(trash)
        guard let restored = store.selected else { throw CheckFailure() }
        let contents = try String(contentsOf: restored, encoding: .utf8)
        try verify(store.metadata.details(for: restored) == details && contents == source)
        store.duplicate(restored)
        guard let copy = store.selected, copy != restored else { throw CheckFailure() }
        try verify(store.metadata.details(for: copy).lastOpened == nil)
        try verify(store.metadata.details(for: copy).style == .standard)
        store.metadata.setStyle(nil, for: copy)
        try verify(store.metadata.details(for: copy).style == nil && store.metadata.details(for: restored).style == .standard)
        store.discard(restored)
        guard let deleted = store.deleted.first else { throw CheckFailure() }
        store.purge(deleted)
        try verify(store.metadata.details(for: deleted) == DocumentDetails() && store.failure == nil)
        print("Library verbosity, row labels, pin order, status and metadata lifecycle passed")
    }
}
