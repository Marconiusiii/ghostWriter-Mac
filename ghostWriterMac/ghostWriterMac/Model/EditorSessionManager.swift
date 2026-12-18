import Foundation
import Observation

enum EditorDocumentLocation: Equatable {
	case library(URL)
	case external(URL)
	case untitled

	var url: URL? {
		switch self {
		case .library(let url), .external(let url): url
		case .untitled: nil
		}
	}

	var libraryURL: URL? {
		guard case .library(let url) = self else { return nil }
		return url
	}
}

@MainActor @Observable final class EditorSessionManager {
	private(set) var all: [EditorSession] = []
	private let externalPositions: EditorPositionStore

	init(defaults: UserDefaults) {
		externalPositions = EditorPositionStore(defaults: defaults, storageKey: "externalEditingPositions",
												useFullPath: true)
	}

	var library: [(session: EditorSession, url: URL)] {
		all.compactMap { session in
			session.libraryURL.map { (session, $0) }
		}
	}

	func existing(at url: URL) -> EditorSession? {
		let path = url.standardizedFileURL.path
		return all.first { $0.url?.standardizedFileURL.path == path }
	}

	func openLibrary(_ url: URL, positions: EditorPositionStore, metadata: DocumentLibraryMetadataStore) throws -> EditorSession {
		if let session = existing(at: url) {
			guard session.libraryURL != nil else { throw DocumentAvailability.busy }
			return session
		}
		let session = try EditorSession(location: .library(url), positions: positions, metadata: metadata)
		all.append(session)
		return session
	}

	func openExternal(_ url: URL) throws -> EditorSession {
		try openExternal(ExternalMarkdownDocument(url))
	}

	func openExternal(_ document: ExternalMarkdownDocument) throws -> EditorSession {
		if let session = existing(at: document.url) { return session }
		let session = try EditorSession(location: .external(document.url), positions: externalPositions)
		session.externalDocument = document
		all.append(session)
		return session
	}

	func untitled(text: String = "") throws -> EditorSession {
		let session = try EditorSession(location: .untitled, text: text)
		all.append(session)
		return session
	}

	func finish(_ session: EditorSession) {
		session.finish()
		all.removeAll { $0 === session }
	}

	func firstSaveFailure(in sessions: [EditorSession]) -> EditorSession? {
		var failure: EditorSession?
		for session in sessions where !session.prepareToClose() {
			if failure == nil { failure = session }
		}
		return failure
	}
}
