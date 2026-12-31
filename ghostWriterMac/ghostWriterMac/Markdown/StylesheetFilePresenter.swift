import Foundation

// Keep access to the original CSS for exactly the lifetime of its registration.
nonisolated final class StylesheetFilePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
	let presentedItemOperationQueue: OperationQueue = {
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = 1
		return queue
	}()
	private let lock = NSLock()
	private var location: URL
	private let changed: @Sendable () -> Void

	var presentedItemURL: URL? { lock.withLock { location } }

	private init(url: URL, changed: @escaping @Sendable () -> Void) {
		location = url
		self.changed = changed
	}

	func presentedItemDidChange() { changed() }

	func presentedItemDidMove(to newURL: URL) {
		lock.withLock { location = newURL }
		changed()
	}

	func accommodatePresentedItemDeletion(completionHandler: @escaping (Error?) -> Void) {
		completionHandler(nil)
		changed()
	}

	final class Registration: Sendable {
		private let presenter: StylesheetFilePresenter
		private let access: URL?

		init(file: CustomStylesheet, changed: @escaping @Sendable () -> Void) throws {
			let url = try file.sourceURL()
			access = url.startAccessingSecurityScopedResource() ? url : nil
			presenter = StylesheetFilePresenter(url: url, changed: changed)
			NSFileCoordinator.addFilePresenter(presenter)
		}

		deinit {
			NSFileCoordinator.removeFilePresenter(presenter)
			access?.stopAccessingSecurityScopedResource()
		}
	}
}
