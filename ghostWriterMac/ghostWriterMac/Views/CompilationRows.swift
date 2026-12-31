import SwiftUI

struct CompilationRows: View {
	@Binding var selection: CompilationSelection
	@Binding var expanded: Set<URL>
	let editing: Bool
	var parentIncluded = true
	let announce: (DocumentPlacement) -> Void

	var body: some View {
		ForEach($selection.items) { (item: Binding<CompilationItem>) in
			row(item)
		}
		.onMove(perform: moveAction)
	}

	private var moveAction: ((IndexSet, Int) -> Void)? {
		guard editing, selection.items.count > 1 else { return nil }
		return { offsets, destination in
			move(from: offsets, to: destination)
		}
	}

	@ViewBuilder private func row(_ item: Binding<CompilationItem>) -> some View {
		let url = item.wrappedValue.id
		if let children = Binding(item.children), !children.wrappedValue.items.isEmpty {
			DisclosureGroup(isExpanded: expansion(for: url)) {
				AnyView(CompilationRows(selection: children, expanded: $expanded, editing: editing,
					parentIncluded: parentIncluded && item.wrappedValue.isIncluded, announce: announce))
			} label: {
				label(item)
			}
			.tag(url)
		} else {
			label(item).tag(url)
		}
	}

	@ViewBuilder private func label(_ item: Binding<CompilationItem>) -> some View {
		let url = item.wrappedValue.id
		if editing {
			let included = parentIncluded && item.wrappedValue.isIncluded
			let kind = url.hasDirectoryPath ? String(localized: "Folder") : String(localized: "Document")
			let status = included ? String(localized: "Included") : String(localized: "Excluded")
			Label("\(url.libraryTitle), \(kind), \(status)", systemImage: url.hasDirectoryPath ? "folder" : "doc")
				.ghostRow()
				.contextMenu { actions(for: url) }
				.accessibilityActions { actions(for: url) }
		} else {
			Toggle(isOn: item.isIncluded) {
				if url.hasDirectoryPath {
					Label("\(url.libraryTitle) Folder", systemImage: "folder")
				} else {
					Text(verbatim: url.libraryTitle)
				}
			}
			.toggleStyle(.checkbox)
			.ghostControl()
			.ghostRow()
			.disabled(!parentIncluded)
		}
	}

	private func expansion(for url: URL) -> Binding<Bool> {
		Binding(get: { expanded.contains(url) }, set: { open in
			if open { expanded.insert(url) } else { expanded.remove(url) }
		})
	}

	@ViewBuilder private func actions(for url: URL) -> some View {
		if editing, let index = selection.items.firstIndex(where: { $0.id == url }) {
			ForEach(DocumentStep.allCases, id: \.self) { step in
				if selection.placement(at: index, for: step) != nil {
					Button(NSLocalizedString(step.rawValue, comment: "")) {
						if let target = selection.move(url, step: step) { announce(target) }
					}
				}
			}
		}
	}

	private func move(from offsets: IndexSet, to destination: Int) {
		if let target = selection.move(from: offsets, to: destination) { announce(target) }
	}
}
