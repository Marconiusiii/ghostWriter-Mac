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
	private let externalLanguages: ExternalDocumentLanguageStore
	private let externalPositions: EditorPositionStore

	init(defaults: UserDefaults) {
		externalLanguages = ExternalDocumentLanguageStore(defaults: defaults)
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
		let url = url.standardizedFileURL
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
		let session = try EditorSession(location: .external(document.url), positions: externalPositions,
										externalLanguages: externalLanguages)
		session.externalDocument = document
		all.append(session)
		return session
	}

	func untitled(text: String = "") throws -> EditorSession {
		let names = Set(all.map(\.title))
		var name = String(localized: "Untitled")
		var number = 1
		while names.contains(name) {
			number += 1
			name = String(localized: "Untitled \(number)")
		}
		let session = try EditorSession(location: .untitled, externalLanguages: externalLanguages, text: text, draftTitle: name)
		all.append(session)
		return session
	}

	func saveDraft(_ session: EditorSession, to document: ExternalMarkdownDocument, replacing: Bool) throws {
		guard !session.closed, session.url == nil, existing(at: document.url) == nil else {
			throw LibraryError.exists
		}
		if replacing {
			try DocumentAvailability.requireLocal(document.url)
			let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
			if let target = try document.url.resourceValues(forKeys: key).fileResourceIdentifier {
				for case let url? in all.map(\.url) {
					if let identifier = try? url.resourceValues(forKeys: key).fileResourceIdentifier,
						identifier.isEqual(target) { throw LibraryError.exists }
				}
			}
		}
		let text = session.buffer.currentText
		let data = Data(text.utf8)
		try CoordinatedFileAccess.write(document.url, options: replacing ? .forReplacing : []) { target in
			try data.write(to: target, options: replacing ? .atomic : .withoutOverwriting)
		}
		session.adoptFile(.external(document.url), text: text, positions: externalPositions, document: document)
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
