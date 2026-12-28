import SwiftUI

/// The chosen folder is the scope. Only its contents have inclusion choices.
nonisolated struct CompilationSelection: Equatable, Sendable {
	let directory: URL
	var items: [CompilationItem]

	var includedDocuments: [URL] {
		var result: [URL] = []
		appendDocuments(to: &result)
		return result
	}

	private func appendDocuments(to result: inout [URL]) {
		for item in items where item.isIncluded {
			if let children = item.children {
				children.appendDocuments(to: &result)
			} else {
				result.append(item.id)
			}
		}
	}

	// Reorder siblings in this export only. A folder carries its selection with it.
	@discardableResult
	@MainActor mutating func move(_ source: URL, to placement: DocumentPlacement) -> Bool {
		guard let from = items.firstIndex(where: { $0.id == source }) else { return false }
		let destination: Int
		switch placement {
		case .top: destination = 0
		case .bottom: destination = items.count
		case .above(let neighbor), .below(let neighbor):
			guard let index = items.firstIndex(where: { $0.id == neighbor }) else { return false }
			destination = placement == .above(neighbor) ? index : index + 1
		case .folder: return false
		}
		guard destination != from, destination != from + 1 else { return false }
		items.move(fromOffsets: IndexSet(integer: from), toOffset: destination)
		return true
	}
}
