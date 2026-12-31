import Foundation

nonisolated enum CoordinatedFileAccess {
	static func read(_ url: URL) throws -> Data {
		try DocumentAvailability.requireLocal(url)
		var error: NSError?
		var result: Result<Data, Error>?
		NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { file in
			result = Result { try Data(contentsOf: file) }
		}
		if let error { throw error }
		guard let result else { throw CocoaError(.fileReadUnknown) }
		return try result.get()
	}

	static func write<T>(_ url: URL, options: NSFileCoordinator.WritingOptions = [],
						_ operation: (URL) throws -> T) throws -> T {
		try coordinatedWrite(url, options: options) { file, _ in try operation(file) }
	}

	static func coordinatedWrite<T>(_ url: URL, options: NSFileCoordinator.WritingOptions = [],
		_ operation: (URL, NSFileCoordinator) throws -> T) throws -> T {
		let coordinator = NSFileCoordinator()
		var error: NSError?
		var result: Result<T, Error>?
		coordinator.coordinate(writingItemAt: url, options: options, error: &error) { file in
			result = Result { try operation(file, coordinator) }
		}
		if let error { throw error }
		guard let result else { throw CocoaError(.fileWriteUnknown) }
		return try result.get()
	}

	static func move(_ source: URL, to target: URL) throws {
		let coordinator = NSFileCoordinator()
		var error: NSError?
		var result: Result<Void, Error>?
		coordinator.coordinate(writingItemAt: source, options: .forMoving,
								writingItemAt: target, options: [], error: &error) { from, to in
			result = Result { try moveWithinWrite(from, to: to, coordinator: coordinator) }
		}
		if let error { throw error }
		guard let result else { throw CocoaError(.fileWriteUnknown) }
		try result.get()
	}

	static func moveWithinWrite(_ from: URL, to: URL, coordinator: NSFileCoordinator) throws {
		// The sandboxed app needs the paired access handoff. A
		// standalone command-line check has no sandbox extension.
		let app = Bundle.main.bundleURL.pathExtension == "app"
		if app { coordinator.item(at: from, willMoveTo: to) }
		try FileManager.default.moveItem(at: from, to: to)
		if app { coordinator.item(at: from, didMoveTo: to) }
	}

	static func save(_ text: String, replacing original: Data, at url: URL) throws -> Data {
		let data = Data(text.utf8)
		return try write(url, options: .forReplacing) { target in
			try DocumentAvailability.requireLocal(target)
			guard try Data(contentsOf: target) == original else { throw LibraryError.changed }
			try data.write(to: target, options: .atomic)
			return data
		}
	}
}
