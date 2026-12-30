import Foundation

nonisolated enum CompilationSourceError: LocalizedError {
	case empty
	case unreadable(path: String, cause: Error)

	var errorDescription: String? {
		switch self {
		case .empty:
			String(localized: "Include at least one document in the compilation.")
		case .unreadable(let path, let cause):
			String(localized: "Could not read \(path). \(cause.localizedDescription)")
		}
	}
}

extension DocumentStore {
	func compilationSources(for selection: CompilationSelection,
							progress: (Int, Int, String) -> Void = { _, _, _ in }) async throws -> [CompilationSource] {
		try Task.checkCancellation()
		guard !disconnected else { throw DocumentAvailability.unavailable }
		let library = try library(for: selection.directory).root
		let directory = selection.directory
		guard directory == library || (directory.hasDirectoryPath && containsItem(directory)) else {
			throw LibraryError.invalidLocation
		}
		// Capture every editor and language together before suspending for file access.
		let inputs = try selection.includedDocuments.map { file in
			try Task.checkCancellation()
			let path = DocumentStorageKey.key(for: file, relativeTo: directory)
			guard file.standardizedFileURL.pathComponents.starts(with: directory.pathComponents),
				!file.hasDirectoryPath, containsItem(file) else {
				throw CompilationSourceError.unreadable(path: path, cause: CocoaError(.fileReadNoSuchFile))
			}
			let editor = session(for: file)
			let language = editor?.details.language ?? metadata.details(for: file).language
			return CompilationInput(file: file, path: path, language: DocumentLanguage.resolvedTag(language),
									text: editor?.buffer.currentText, remote: remoteOnly.contains(file))
		}
		guard !inputs.isEmpty else { throw CompilationSourceError.empty }
		var sources = [CompilationSource]()
		for input in inputs {
			try Task.checkCancellation()
			progress(sources.count, inputs.count, input.path)
			try Task.checkCancellation()
			do {
				let markdown: String
				if let text = input.text { markdown = text }
				else { markdown = try await input.read(in: directory) }
				sources.append(CompilationSource(sourceURL: input.file, markdown: markdown,
												language: input.language, libraryRoot: library))
			} catch is CancellationError {
				throw CancellationError()
			} catch {
				try Task.checkCancellation()
				throw CompilationSourceError.unreadable(path: input.path, cause: error)
			}
		}
		try Task.checkCancellation()
		return sources
	}
}

private nonisolated struct CompilationInput: Sendable {
	let file: URL
	let path: String
	let language: String
	let text: String?
	let remote: Bool

	@concurrent
	func read(in directory: URL) async throws -> String {
		try Task.checkCancellation()
		guard file.resolvingSymlinksInPath().pathComponents.starts(with: directory.resolvingSymlinksInPath().pathComponents) else {
			throw CocoaError(.fileReadNoPermission)
		}
		if remote {
			try FileManager.default.startDownloadingUbiquitousItem(at: file)
			try await waitForDownload()
		}
		let data: Data
		do {
			data = try CoordinatedFileAccess.read(URL(fileURLWithPath: file.path))
		} catch DocumentAvailability.downloading {
			// The file was evicted after selection. The coordinated read requested it again.
			try await waitForDownload()
			data = try CoordinatedFileAccess.read(URL(fileURLWithPath: file.path))
		}
		try Task.checkCancellation()
		guard let text = String(data: data, encoding: .utf8) else {
			throw CocoaError(.fileReadInapplicableStringEncoding)
		}
		return text
	}

	private func waitForDownload() async throws {
		while true {
			try Task.checkCancellation()
			let fresh = URL(fileURLWithPath: file.path)
			let values = try fresh.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey,
				.ubiquitousItemDownloadingErrorKey, .ubiquitousItemHasUnresolvedConflictsKey])
			if let error = values.ubiquitousItemDownloadingError { throw error }
			if values.ubiquitousItemHasUnresolvedConflicts == true { throw DocumentAvailability.conflict(path) }
			if values.ubiquitousItemDownloadingStatus != .notDownloaded { return }
			try await Task.sleep(for: .milliseconds(200))
		}
	}
}
