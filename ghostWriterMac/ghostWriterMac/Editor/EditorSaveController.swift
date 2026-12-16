import Foundation

@MainActor final class EditorSaveController {
    private var pending: Task<Void, Never>?

    func schedule(_ save: @escaping @MainActor () -> Void) {
        pending?.cancel()
        pending = Task {
            do { try await Task.sleep(for: .milliseconds(500)) }
            catch { return }
            save()
        }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }
}
