import Foundation
import NaturalLanguage

/// Matches the editor's whitespace-delimited word and Swift Character counts.
nonisolated struct FolderTextCount: Equatable, Sendable {
	var words = 0
	var characters = 0
	var sentences = 0

	static func count(_ text: String, includeSentences: Bool = true) throws -> Self {
		var result = Self()
		var insideWord = false
		for character in text {
			if result.characters % 4096 == 0 { try Task.checkCancellation() }
			result.characters += 1
			if character.isWhitespace { insideWord = false }
			else if !insideWord { result.words += 1; insideWord = true }
		}
		guard includeSentences else { return result }
		let tokenizer = NLTokenizer(unit: .sentence)
		tokenizer.string = text
		tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
			if Task.isCancelled { return false }
			if text[range].unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) {
				result.sentences += 1
			}
			return true
		}
		try Task.checkCancellation()
		return result
	}
}

struct FolderStatistics {
	var text = FolderTextCount()
	var counted = 0
	var failures: [String] = []
	var attempted: Int { counted + failures.count }
}

extension DocumentStore {
	func countFolder(_ folder: URL, progress: (Int, Int, String) -> Void) async throws -> FolderStatistics {
		try Task.checkCancellation()
		let files = try compilationSelection(in: folder).includedDocuments
		var result = FolderStatistics()
		for file in files {
			try Task.checkCancellation()
			let path = DocumentStorageKey.key(for: file, relativeTo: folder)
			let snapshot = session(for: file)?.buffer.currentText
			let download = snapshot == nil && remoteOnly.contains(file)
			progress(result.attempted, files.count, download ? String(localized: "Downloading \(path)…") : String(localized: "Counting \(path)…"))
			let work = Task.detached(priority: .userInitiated) {
				try Task.checkCancellation()
				if let snapshot { return try FolderTextCount.count(snapshot) }
				if download {
					try FileManager.default.startDownloadingUbiquitousItem(at: file)
					while true {
						try Task.checkCancellation()
						let fresh = URL(fileURLWithPath: file.path)
						let values = try fresh.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey,
							.ubiquitousItemDownloadingErrorKey])
						if let error = values.ubiquitousItemDownloadingError { throw error }
						if values.ubiquitousItemDownloadingStatus != .notDownloaded { break }
						try await Task.sleep(for: .milliseconds(200))
					}
				}
				let data = try CoordinatedFileAccess.read(URL(fileURLWithPath: file.path))
				guard let text = String(data: data, encoding: .utf8) else {
					throw CocoaError(.fileReadInapplicableStringEncoding)
				}
				return try FolderTextCount.count(text)
			}
			do {
				let count = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
				result.text.words += count.words
				result.text.characters += count.characters
				result.text.sentences += count.sentences
				result.counted += 1
			} catch is CancellationError {
				throw CancellationError()
			} catch {
				result.failures.append("\(path): \(error.localizedDescription)")
			}
		}
		try Task.checkCancellation()
		return result
	}
}
