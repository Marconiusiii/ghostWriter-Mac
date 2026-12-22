import Foundation
import ZIPFoundation

nonisolated enum EPUBPackage {

	static func create(entries: [String: Data]) throws -> Data {
		let archive: Archive
		do {
			archive = try Archive(accessMode: .create)
		} catch {
			throw EPUBExportError.couldNotCreateDocument
		}

		// mimetype first, stored rather than deflated.
		try add(path: "mimetype", data: Data("application/epub+zip".utf8), compression: .none, to: archive)

		for path in entries.keys.sorted() where path != "mimetype" {
			try Task.checkCancellation()
			guard let data = entries[path] else { continue }
			try add(path: path, data: data, compression: .deflate, to: archive)
		}

		guard let data = archive.data else {
			throw EPUBExportError.couldNotCreateDocument
		}
		return data
	}

	private static func add(
		path: String,
		data: Data,
		compression: CompressionMethod,
		to archive: Archive
	) throws {
		do {
			try archive.addEntry(
				with: path,
				type: .file,
				uncompressedSize: Int64(data.count),
				compressionMethod: compression,
				provider: { position, size in
					try Task.checkCancellation()
					let start = Int(position)
					return data.subdata(in: start..<(start + size))
				}
			)
		} catch is CancellationError { throw CancellationError() }
		catch { throw EPUBExportError.couldNotCreateDocument }
	}
}

nonisolated enum EPUBExportError: LocalizedError, Equatable, Sendable {
	case couldNotCreateDocument

	var errorDescription: String? {
		switch self {
		case .couldNotCreateDocument:
			return String(localized: "Could not create the EPUB. Check available space and export again.")
		}
	}
}
