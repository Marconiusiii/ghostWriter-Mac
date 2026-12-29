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

extension CompilationSelection {
	var hasReorderableContents: Bool {
		items.count > 1 || items.contains { $0.children?.hasReorderableContents == true }
	}

	@MainActor func placement(at index: Int, for step: DocumentStep) -> DocumentPlacement? {
		guard items.indices.contains(index) else { return nil }
		switch step {
		case .up: return index > 0 ? .above(items[index - 1].id) : nil
		case .down: return index + 1 < items.count ? .below(items[index + 1].id) : nil
		case .top: return index > 0 ? .top : nil
		case .bottom: return index + 1 < items.count ? .bottom : nil
		}
	}

	@MainActor func placement(for source: URL, step: DocumentStep) -> DocumentPlacement? {
		if let index = items.firstIndex(where: { $0.id == source }) {
			return placement(at: index, for: step)
		}
		return childIndex(containing: source).flatMap { items[$0].children?.placement(for: source, step: step) }
	}

	private func childIndex(containing source: URL) -> Int? {
		let path = source.pathComponents
		return items.firstIndex { $0.children != nil && path.starts(with: $0.id.pathComponents) }
	}

	@MainActor mutating func move(_ source: URL, step: DocumentStep) -> DocumentPlacement? {
		if let index = items.firstIndex(where: { $0.id == source }) {
			guard let target = placement(at: index, for: step), move(source, to: target) else { return nil }
			return target
		}
		guard let parent = childIndex(containing: source) else { return nil }
		return items[parent].children?.move(source, step: step)
	}

	// SwiftUI supplies the insertion offset before removing the dragged row.
	@MainActor mutating func move(from offsets: IndexSet, to destination: Int) -> DocumentPlacement? {
		guard offsets.count == 1, let from = offsets.first, items.indices.contains(from),
			(0...items.count).contains(destination), destination != from, destination != from + 1 else { return nil }
		let target: DocumentPlacement = destination < from
			? .above(items[destination].id) : .below(items[destination - 1].id)
		return move(items[from].id, to: target) ? target : nil
	}
}
