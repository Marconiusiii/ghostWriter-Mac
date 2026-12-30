import Foundation

/// One private working directory per compilation. Only the writer closure may use it.
nonisolated final class CompilationResources {
	let directory: URL
	private let folder: String
	private var names = Set<String>()
	private var staged = [URL: String]()
	private(set) var linkedAssets = [String]()

	init(directory: URL, title: String) {
		self.directory = directory
		let name = title.replacingOccurrences(of: "/", with: "-")
		folder = DocumentAssetNaming.available(for: directory.appendingPathComponent(name + ".md"))
	}

	func stage(_ reference: String, from source: CompilationSource, image: Bool) throws -> String {
		try Task.checkCancellation()
		do {
			let url = try source.relativeResource(reference)
			let relative: String
			if let existing = staged[url] {
				relative = existing
			} else {
				let name = DocumentAssetNaming.filename(url.lastPathComponent, used: names)
				relative = folder + "/" + name
				let target = directory.appendingPathComponent(relative)
				if names.isEmpty {
					try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
															withIntermediateDirectories: false)
				}
				try DocumentAvailability.requireLocal(url)
				var coordinationError: NSError?
				var result: Result<Void, Error>?
				NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
					result = Result {
						try Task.checkCancellation()
						try FileManager.default.copyItem(at: file, to: target)
					}
				}
				if let coordinationError { throw coordinationError }
				guard let result else { throw CocoaError(.fileReadUnknown) }
				try result.get()
				names.insert(name)
				staged[url] = relative
			}
			if !image, !linkedAssets.contains(relative) { linkedAssets.append(relative) }
			// Only links carry a query or fragment. Image readers need the exact staged filename.
			return image ? relative : relative + reference.drop { $0 != "?" && $0 != "#" }
		} catch is CancellationError {
			throw CancellationError()
		} catch {
			let path = DocumentStorageKey.key(for: source.sourceURL, relativeTo: source.libraryRoot)
			throw Failure(reference: reference, document: path, cause: error)
		}
	}

	func finish() throws {
		guard !names.isEmpty else { return }
		let marker = directory.appendingPathComponent(folder).appendingPathComponent(DocumentAssetNaming.marker)
		try DocumentAssetNaming.record(Array(names)).write(to: marker, options: .withoutOverwriting)
	}

	struct Failure: LocalizedError {
		let reference: String
		let document: String
		let cause: Error

		var errorDescription: String? {
			String(localized: "Could not include \(reference) from \(document). Check the file location and access permissions.")
		}
	}
}
