import SwiftUI

extension FolderTextCount {
	// Each statistic is one independently readable line in both count sheets.
	@ViewBuilder var resultLines: some View {
		Text("Words: \(words.formatted())")
		Text("Sentences: \(sentences.formatted())")
		Text("Characters: \(characters.formatted())")
	}
}

struct DocumentCountView: View {
	let store: DocumentStore
	let url: URL?
	private var title: String { owner?.title ?? url?.libraryTitle ?? String(localized: "Untitled") }
	var owner: EditorSession? = nil
	@Environment(\.dismiss) private var dismiss
	@State private var result: FolderTextCount?
	@State private var failure: String?
	@State private var progress = String(localized: "Counting document…")

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Word Count").ghostHeading()
			Text(title).font(GhostType.documentTitle)
			if let result {
				result.resultLines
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
		.ghostSheet(String(localized: "Word Count"))
		.task(id: url) { await count() }
	}

	private func count() async {
		do {
			let session = owner ?? url.flatMap { store.session(for: $0) }
			if let url, session == nil, store.remoteOnly.contains(url) {
				progress = String(localized: "Downloading document…")
				try FileManager.default.startDownloadingUbiquitousItem(at: url)
				while store.remoteOnly.contains(url) {
					try await Task.sleep(for: .milliseconds(300))
					let values = try url.resourceValues(forKeys: [.ubiquitousItemDownloadingErrorKey,
																	.ubiquitousItemDownloadingStatusKey])
					if let error = values.ubiquitousItemDownloadingError { throw error }
					if values.ubiquitousItemDownloadingStatus == .current { break }
				}
				progress = String(localized: "Counting document…")
			}
			let snapshot = session?.buffer.currentText
			let file = url
			let work = Task.detached(priority: .userInitiated) {
				let source: String
				if let snapshot {
					source = snapshot
				} else {
					guard let file else { throw CocoaError(.fileReadNoSuchFile) }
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
			if let url, store.remoteOnly.contains(url) {
				failure = String(localized: "Could not download \(title). Check your iCloud connection and try again.")
			} else if (error as? CocoaError)?.code == .fileReadInapplicableStringEncoding {
				failure = String(localized: "Could not count \(title). Save the document as UTF-8 and try again.")
			} else {
				failure = String(localized: "Could not count \(title). \(error.localizedDescription) Check the file's location and permissions.")
			}
		}
	}
}
