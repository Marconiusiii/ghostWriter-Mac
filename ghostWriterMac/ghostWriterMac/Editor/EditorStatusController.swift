import Foundation
import Observation

@MainActor @Observable final class EditorStatusController {
    private(set) var value = ""
    @ObservationIgnored private let buffer: EditorDocumentBuffer
    @ObservationIgnored private var options = DocumentStatusOptions()
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var index: Task<DocumentStatusIndex, Error>?
    @ObservationIgnored private var update: Task<Void, Never>?

    init(buffer: EditorDocumentBuffer) { self.buffer = buffer }

    func configure(visible: Bool, options: DocumentStatusOptions) {
        guard self.visible != visible || self.options != options else { return }
        self.visible = visible
        self.options = options
        textChanged()
        if !visible { value = "" }
    }

    func stop() {
        update?.cancel()
        index?.cancel()
        index = nil
    }

    func textChanged() {
        stop()
        if visible { schedule(delay: 180) }
    }

    func selectionChanged() {
        if visible && index != nil { schedule(delay: 30) }
    }

    func read(_ announce: @escaping @MainActor (String) -> Void) {
        schedule(delay: 0, announce: announce)
    }

    // The text snapshot and its counts survive cursor movement. Hiding the
    // bar releases the snapshot and leaves only explicit reads enabled.
    private func schedule(delay: Int, announce: (@MainActor (String) -> Void)? = nil) {
        update?.cancel()
        if !visible {
            index?.cancel()
            index = nil
        }
        update = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            guard let self, !Task.isCancelled else { return }
            let options = self.options
            if index == nil {
                let source = buffer.readText?() ?? buffer.text
                index = Task.detached(priority: .userInitiated) {
                    try DocumentStatusIndex(text: source, options: options)
                }
            }
            guard let snapshot = try? await index?.value, !Task.isCancelled else { return }
            let selection = buffer.selection
            let work = Task.detached(priority: .userInitiated) {
                try snapshot.status(selection: selection, options: options).description(options: options)
            }
            let result = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: { work.cancel() }
            guard let result, !Task.isCancelled else { return }
            if visible { value = result } else { index = nil }
            announce?(result)
        }
    }
}
