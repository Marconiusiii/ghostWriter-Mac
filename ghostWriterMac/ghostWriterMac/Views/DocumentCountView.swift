import SwiftUI

struct DocumentCountView: View {
    let store: DocumentStore
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var result: FolderTextCount?
    @State private var failure: String?
    @State private var progress = "Counting document…"

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Word Count").ghostHeading()
            Text(url.libraryTitle).font(GhostType.documentTitle)
            if let result {
                LabeledContent("Words", value: result.words.formatted())
                LabeledContent("Sentences", value: result.sentences.formatted())
                LabeledContent("Characters", value: result.characters.formatted())
            } else if let failure {
                Text(failure).fixedSize(horizontal: false, vertical: true)
            } else {
                ProgressView(progress)
            }
            HStack {
                Spacer()
                if result != nil || failure != nil {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).ghostPrimary()
                } else {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).ghostSecondary()
                }
            }
        }
        .ghostSheet("Word Count")
        .task(id: url) { await count() }
    }

    private func count() async {
        do {
            if store.remoteOnly.contains(url), store.session(for: url) == nil {
                progress = "Downloading document…"
                try FileManager.default.startDownloadingUbiquitousItem(at: url)
                while store.remoteOnly.contains(url) {
                    try await Task.sleep(for: .milliseconds(300))
                    let values = try url.resourceValues(forKeys: [.ubiquitousItemDownloadingErrorKey,
                                                                  .ubiquitousItemDownloadingStatusKey])
                    if let error = values.ubiquitousItemDownloadingError { throw error }
                    if values.ubiquitousItemDownloadingStatus == .current { break }
                }
                progress = "Counting document…"
            }
            let buffer = store.session(for: url)?.buffer
            let snapshot = buffer?.readText?() ?? buffer?.text
            let file = url
            let work = Task.detached(priority: .userInitiated) {
                let source: String
                if let snapshot {
                    source = snapshot
                } else {
                    let data = try CoordinatedFileAccess.read(file)
                    guard let text = String(data: data, encoding: .utf8) else {
                        throw CocoaError(.fileReadInapplicableStringEncoding)
                    }
                    source = text
                }
                return try FolderTextCount.count(source)
            }
            result = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: { work.cancel() }
        } catch is CancellationError {
            return
        } catch {
            if store.remoteOnly.contains(url) {
                failure = "Could not download \(url.libraryTitle). Check your iCloud connection and try again."
            } else if (error as? CocoaError)?.code == .fileReadInapplicableStringEncoding {
                failure = "Could not count \(url.libraryTitle). Save the document as UTF-8 and try again."
            } else {
                failure = "Could not count \(url.libraryTitle). \(error.localizedDescription) Check the file's location and permissions."
            }
        }
    }
}
