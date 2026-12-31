import Foundation

enum DocumentImporter {
	nonisolated enum Failure: LocalizedError {
		case unsupported, encoding, read, write, tooLarge
		var errorDescription: String? {
			switch self {
			case .unsupported: String(localized: "Choose a Markdown, plain text, Word (.docx) or PowerPoint (.pptx) file.")
			case .encoding: String(localized: "Save the text as UTF-8 and import it again.")
			case .read: String(localized: "Check that the file is available and you have permission to read it.")
			case .write: String(localized: "Check available space and write access, or choose another folder.")
			case .tooLarge: String(localized: "Choose a file of 134 MB or less.")
			}
		}
	}

	struct Report {
		struct Problem: Identifiable {
			let id = UUID()
			let name: String
			let reason: String
		}
		var imported: [URL] = []
		var notices: [Problem] = []
		var failures: [Problem] = []
		var cancelled = false
	}

	typealias Review = @MainActor (URL, DocumentAssets.Collection) async -> DocumentAssets.Images?

	// Process one file at a time to keep memory bounded and recovery sheets in order.
	static func run(_ sources: [URL], destination: URL, settings: AppSettings, includeImages: Bool,
					progress: (Int, URL) -> Void, review: Review,
					canWrite: () -> Bool = { true }) async -> Report {
		let options = settings.powerPointImportOptions
		var report = Report()
		for (index, source) in sources.enumerated() {
			if Task.isCancelled { report.cancelled = true; break }
			progress(index, source)
			let project = ProjectResourceResolver.Project(document: source, folders: settings.projectFolders.folders,
				websiteRoot: settings.websiteRoots.root(for: source))
			var writing = false
			do {
				let conversion = try await background {
					try MarkdownDocumentImport(source: source, project: project, includeImages: includeImages,
						powerPointOptions: options)
				}
				try Task.checkCancellation()
				let resources = conversion.resources
				let located: DocumentAssets.Images
				if resources.missing.isEmpty && resources.outside.isEmpty {
					located = [:]
				} else {
					guard let recovered = await review(source, resources) else { throw CancellationError() }
					located = recovered
				}
				try Task.checkCancellation()
				guard canWrite() else { throw Failure.write }
				writing = true
				let url = try await background {
					try conversion.place(source: source, in: destination, located: located)
				}
				report.imported.append(url)
				if !conversion.notices.isEmpty {
					report.notices.append(.init(name: source.lastPathComponent, reason: conversion.notices.joined(separator: " ")))
				}
			} catch is CancellationError {
				report.cancelled = true
				break
			} catch {
				let reason: String
				if error is Failure || error is WordConversionError || error is PowerPointImportError || error is DocumentAvailability || error is DocumentAssets.Failure {
					reason = error.localizedDescription
				} else if (error as? CocoaError)?.code == .fileReadTooLarge {
					reason = Failure.tooLarge.localizedDescription
				} else {
					reason = (writing ? Failure.write : Failure.read).localizedDescription
				}
				report.failures.append(.init(name: source.lastPathComponent, reason: reason))
			}
		}
		return report
	}

	private static func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
		let worker = Task.detached(priority: .userInitiated) {
			try Task.checkCancellation()
			return try work()
		}
		return try await withTaskCancellationHandler {
			try await worker.value
		} onCancel: { worker.cancel() }
	}
}
