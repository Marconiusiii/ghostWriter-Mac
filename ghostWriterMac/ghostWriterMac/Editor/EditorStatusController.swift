import Foundation
import Observation

@MainActor @Observable final class EditorStatusController {
    private(set) var value = ""
    @ObservationIgnored private let buffer: EditorDocumentBuffer
    @ObservationIgnored private var options = DocumentStatusOptions()
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var displayedSelection: NSRange?
    @ObservationIgnored private var index: Task<DocumentStatusIndex, Error>?
    @ObservationIgnored private var update: Task<Void, Never>?
    @ObservationIgnored private var reads: [UUID: Task<Void, Never>] = [:]

    init(buffer: EditorDocumentBuffer) { self.buffer = buffer }

    func configure(visible: Bool, options: DocumentStatusOptions) {
        guard self.visible != visible || self.options != options else { return }
        self.visible = visible
        self.options = options
        textChanged()
        if !visible { value = "" }
    }

    func stop() {
        for read in reads.values { read.cancel() }
        reads.removeAll()
        invalidate()
    }

    private func invalidate() {
        update?.cancel()
        // An explicit read owns the snapshot it requested, even if an edit
        // invalidates that snapshot for subsequent visual updates.
        if reads.isEmpty { index?.cancel() }
        index = nil
        displayedSelection = nil
    }

    func textChanged() {
        invalidate()
        if visible { schedule(delay: 180) }
    }

    func selectionChanged() {
        if visible && index != nil { schedule(delay: 30) }
    }

    private func currentIndex() -> Task<DocumentStatusIndex, Error> {
        if let index { return index }
        let source = buffer.readText?() ?? buffer.text
        let options = options
        let work = Task.detached(priority: .userInitiated) {
            try DocumentStatusIndex(text: source, options: options)
        }
        if visible { index = work }
        return work
    }

    func documentLines() async throws -> LineNavigation {
        if let index { return try await index.value.lines }
        // With the bar hidden, only compute line starts, never statistics.
        let source = buffer.readText?() ?? buffer.text
        let work = Task.detached(priority: .userInitiated) { try LineNavigation(text: source) }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: { work.cancel() }
    }

    func read(_ announce: @escaping @MainActor (String) -> Void) {
        let selection = buffer.selection
        if visible && displayedSelection == selection {
            announce(value)
            return
        }

        // Skip the visual debounce. A selection notification must never cancel
        // the user's request or change the position being reported.
        let snapshot = currentIndex()
        let options = options
        let id = UUID()
        reads[id] = Task { [weak self] in
            defer { self?.reads[id] = nil }
            guard let result = await Self.describe(snapshot, selection: selection, options: options),
                  !Task.isCancelled, self != nil else { return }
            announce(result)
        }
    }

    private func schedule(delay: Int) {
        update?.cancel()
        update = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard let self, !Task.isCancelled else { return }
            let selection = buffer.selection
            guard displayedSelection != selection,
                  let result = await Self.describe(currentIndex(), selection: selection, options: options),
                  !Task.isCancelled else { return }
            displayedSelection = selection
            value = result
        }
    }

    private static func describe(_ index: Task<DocumentStatusIndex, Error>, selection: NSRange,
                                 options: DocumentStatusOptions) async -> String? {
        guard !Task.isCancelled, let snapshot = try? await index.value, !Task.isCancelled else { return nil }
        let work = Task.detached(priority: .userInitiated) {
            try snapshot.status(selection: selection, options: options).description(options: options)
        }
        return await withTaskCancellationHandler {
            try? await work.value
        } onCancel: { work.cancel() }
    }
}
