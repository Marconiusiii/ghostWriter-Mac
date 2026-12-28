import Foundation

nonisolated struct CompilationItem: Identifiable, Equatable, Sendable {
	let id: URL
	var isIncluded: Bool
	// An empty folder still has a selection. Only documents have no children.
	var children: CompilationSelection?
}
