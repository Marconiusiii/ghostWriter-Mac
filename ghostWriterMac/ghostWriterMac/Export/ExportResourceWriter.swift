import Foundation
import Darwin

// Prepare the document and collect all review items before creating any files.
nonisolated struct ExportResourceWriter: Sendable {
	struct Review: Sendable {
		var missing = Set<String>()
		var missingImages = Set<String>()
		var outside = Set<String>()
		var needsAccess: URL?
		var required: Bool { !missing.isEmpty || !outside.isEmpty }
	}

	struct Copy: Sendable {
		enum Contents: Sendable {
			case image(Data)
			// Private compilation staging files need no security-scoped bookmark.
			case linked(URL, ProjectFolder.Access?)
		}
		let name: String
		let contents: Contents

		// Foundation shortens /private/var to /var. Resolve that system alias before
		// opening with O_NOFOLLOW_ANY, but reject a redirected project directory.
		private func physicalPath(_ url: URL) throws -> String {
			let parent = url.deletingLastPathComponent()
			guard let path = realpath(parent.path, nil) else { throw DocumentExporter.Failure.unreadable(name) }
			defer { free(path) }
			let physical = URL(fileURLWithPath: String(cString: path), isDirectory: true)
			guard parent.standardizedFileURL.pathComponents == physical.standardizedFileURL.pathComponents else {
				throw DocumentExporter.Failure.accessChanged
			}
			return physical.appendingPathComponent(url.lastPathComponent, isDirectory: false).path
		}

		func write(to url: URL) throws {
			switch contents {
			case .image(let data):
				try data.write(to: url, options: .withoutOverwriting)
			case .linked(let source, let scope):
				try withExtendedLifetime(scope) {
					// Only stream the regular file that was reviewed. Never copy a directory or a symlink.
					let descriptor = open(try physicalPath(source), O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK)
					guard descriptor >= 0 else { throw DocumentExporter.Failure.unreadable(name) }
					let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
					defer { try? input.close() }
					var info = stat()
					guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
						throw DocumentExporter.Failure.unreadable(name)
					}
					let output = open(try physicalPath(url), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY, 0o600)
					guard output >= 0 else { throw DocumentExporter.Failure.write(name) }
					let handle = FileHandle(fileDescriptor: output, closeOnDealloc: true)
					do {
						var remaining = info.st_size
						while remaining > 0 {
							try Task.checkCancellation()
							guard let data = try input.read(upToCount: Int(min(remaining, 262144))), !data.isEmpty else {
								throw DocumentExporter.Failure.unreadable(name)
							}
							try handle.write(contentsOf: data)
							remaining -= off_t(data.count)
						}
						try handle.close()
					} catch {
						try? handle.close()
						unlink(url.path)
						throw error
					}
				}
			}
		}
	}

	let destination: URL
	let data: Data
	let review: Review
	let folder: URL?
	let copies: [Copy]

	static func availableFolder(for destination: URL) -> URL {
		let directory = destination.deletingLastPathComponent()
		let name = destination.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping + " Files"
		var candidate = directory.appendingPathComponent(name, isDirectory: true)
		var number = 2
		while FileManager.default.fileExists(atPath: candidate.path) {
			candidate = directory.appendingPathComponent("\(name) \(number)", isDirectory: true)
			number += 1
		}
		return candidate
	}

	func write(reviewed: Bool = false) throws {
		guard reviewed || !review.required else { throw DocumentExporter.Failure.review }
		var created: [URL] = []
		var createdFolder: URL?
		do {
			if let folder {
				// Exclusive creation prevents merging with an existing folder, even after review.
				guard mkdir(folder.path, 0o700) == 0 else { throw DocumentExporter.Failure.write(folder.lastPathComponent) }
				createdFolder = folder
				for copy in copies {
					try Task.checkCancellation()
					let url = folder.appendingPathComponent(copy.name, isDirectory: false)
					try copy.write(to: url)
					created.append(url)
				}
			}
			try Task.checkCancellation()
			try data.write(to: destination, options: .atomic)
		} catch {
			for url in created { unlink(url.path) }
			if let createdFolder { rmdir(createdFolder.path) }
			if error is CancellationError { throw CancellationError() }
			if let failure = error as? DocumentExporter.Failure { throw failure }
			throw DocumentExporter.Failure.write(destination.lastPathComponent)
		}
	}
}
