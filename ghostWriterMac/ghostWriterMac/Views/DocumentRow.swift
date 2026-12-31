import SwiftUI
import UniformTypeIdentifiers

struct DocumentRow: View {
	@Environment(AppSettings.self) private var settings
	let store: DocumentStore
	let url: URL
	let dragOrder: ManualOrder?
	@Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
	@GestureState private var pressing = false
	@State private var height: CGFloat = 0

	private var multiple: Bool { store.selection.count > 1 && store.selection.contains(url) }

	var body: some View {
		let actions = store.metadata.details(for: url)
		let movement = voiceOver ? store.documentDrag.movementLabel(for: url, order: dragOrder, in: store) : nil
		Group {
			if url.hasDirectoryPath {
				let expanded = store.disclosureState(for: url)
				Label {
					Text(verbatim: url.libraryTitle)
				} icon: {
					rowIcon("folder")
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.ghostRow()
				.accessibilityLabel(Text(verbatim: movement ?? String(localized: "\(url.libraryTitle), Folder")))
				.folderDisclosureValue(expanded, dragging: movement != nil)
				.accessibilityAction { store.activateItem(url) }
				.accessibilityActions {
					if !multiple {
						FolderCountButton(store: store, folder: url)
						ExportCompilationButton(store: store, folder: url)
					}
				}
				.accessibilityDropPoint(.center, description: Text("Into \(url.libraryTitle)"))
			} else {
				document(actions, movement: movement)
			}
		}
		.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
		.onDrag { store.dragProvider(for: url, voiceOver: voiceOver) }
		.simultaneousGesture(voiceOver ? heldRow : nil)
		.onChange(of: pressing) { _, pressed in
			if !pressed { store.documentDrag.endHold(url) }
		}
		.onDrop(of: [.utf8PlainText], delegate: LibraryDrop(drag: store.documentDrag, row: url, height: height))
		.overlay(alignment: .top) { insertionMark(below: false) }
		.overlay(alignment: .bottom) { insertionMark(below: true) }
		.accessibilityDragPoint(.center, description: Text("Drag \(url.libraryTitle)"))
		.documentDropPoints(url: url, enabled: store.canReorder(url))
		.overlay {
			if store.documentDrag.indicator == .folder(url) {
				RoundedRectangle(cornerRadius: 5).strokeBorder(GhostPalette.accent, lineWidth: 2)
			}
		}
		.accessibilityActions {
			if !multiple {
				Button(actions.compilationAction) { store.metadata.toggleInclusion(url) }
			}
		}
	}

	private func rowIcon(_ symbol: String) -> some View {
		Image(systemName: symbol)
			.frame(width: GhostSize.icon)
			.accessibilityHidden(true)
	}

	private func document(_ actions: DocumentDetails, movement: String?) -> some View {
		let row = DocumentRowPresentation(
			document: store.document(for: url),
			details: actions,
			folder: store.location == .all || store.location == .recents ? store.folderName(url.deletingLastPathComponent()) : nil,
			fields: store.location == .recents || (store.location == .all && store.cloudStorage != nil) ? settings.fileListFields.union([.folder]) : settings.fileListFields
		)
		return Label {
			Text(label(for: row))
		} icon: {
			rowIcon("doc.text")
		}
		.fixedSize(horizontal: false, vertical: true)
		.frame(maxWidth: .infinity, alignment: .leading)
		.ghostRow()
		.accessibilityLabel(Text(verbatim: movement ?? row.accessibilityLabel))
		.accessibilityAction { store.openItems(store.items(for: url)) }
		.accessibilityActions {
			if !multiple {
				Button("Word Count") { store.sheet = .wordCount(url) }
				DocumentLanguageButton(store: store, url: url)
				Button("Export...") { store.sheet = .export(url) }
				Button(actions.pinAction) { store.metadata.togglePin(url) }
			}
		}
	}

	// Observe the press alongside the native list, without recognizing VO keys
	// or starting a drag for a normal click.
	private var heldRow: some Gesture {
		DragGesture(minimumDistance: 0)
			.updating($pressing) { _, active, _ in active = true }
			.onChanged { _ in store.documentDrag.hold(url, in: store) }
			.onEnded { _ in store.documentDrag.release(url) }
	}

	@ViewBuilder private func insertionMark(below: Bool) -> some View {
		if store.documentDrag.indicator == .row(url, below: below) {
			Rectangle().fill(GhostPalette.accent).frame(height: 3)
		}
	}

	private func label(for row: DocumentRowPresentation) -> AttributedString {
		var label = AttributedString(row.pinned ? String(localized: "\(row.title), Pinned") : row.title)
		label.font = GhostType.documentTitle
		if !row.detail.isEmpty {
			var detail = AttributedString("\n" + row.detail)
			detail.font = GhostType.detail
			if !store.selection.contains(url) { detail.foregroundColor = GhostPalette.secondary }
			label.append(detail)
		}
		return label
	}
}

private extension View {
	@ViewBuilder
	func folderDisclosureValue(_ expanded: Bool?, dragging: Bool) -> some View {
		if let expanded {
			let value = expanded ? Text("Expanded") : Text("Collapsed")
			if #available(macOS 15, *) {
				accessibilityValue(value, isEnabled: !dragging)
			} else {
				accessibilityValue(dragging ? Text(verbatim: "") : value)
			}
		} else {
			self
		}
	}
}

extension View {
	@ViewBuilder
	func documentDropPoints(url: URL, enabled: Bool) -> some View {
		if enabled {
			self.accessibilityDropPoint(UnitPoint(x: 0.5, y: 0.25), description: Text("Above \(url.libraryTitle)"))
				.accessibilityDropPoint(UnitPoint(x: 0.5, y: 0.75), description: Text("Below \(url.libraryTitle)"))
		} else {
			self
		}
	}

	func folderDestination(store: DocumentStore, url: URL, name: String) -> some View {
		self.onDrop(of: [.utf8PlainText], delegate: LibraryDrop(drag: store.documentDrag, folder: url))
			.accessibilityDropPoint(.center, description: Text("Into \(name)"))
			.overlay {
				if store.documentDrag.indicator == .folder(url) {
					RoundedRectangle(cornerRadius: 5).strokeBorder(GhostPalette.accent, lineWidth: 2)
				}
			}
	}
}

// The provider lives for the native drag. On older systems releasing it is
// also the cancellation signal when the pointer ends outside every target.
nonisolated private final class MovementLifetime: Sendable {
	let finish: @MainActor @Sendable () -> Void
	init(finish: @escaping @MainActor @Sendable () -> Void) { self.finish = finish }
	deinit {
		let callback: @MainActor @Sendable () -> Void = finish
		Task { @MainActor in callback() }
	}
}

extension DocumentStore {
	func dragProvider(for url: URL, voiceOver: Bool) -> NSItemProvider {
		let token = documentDrag.begin(url, in: self, voiceOver: voiceOver)
		let lifetime = MovementLifetime { [weak documentDrag] in
			if documentDrag?.id == token { documentDrag?.cancel() }
		}
		// Neither a file URL nor document contents leave the application.
		let provider = NSItemProvider()
		provider.registerDataRepresentation(for: .utf8PlainText, visibility: .ownProcess) { @Sendable [lifetime] completion in
			withExtendedLifetime(lifetime) { completion(Data(token.uuidString.utf8), nil) }
			return nil
		}
		return provider
	}
}

struct LibraryDrop: DropDelegate {
	let drag: DocumentDrag
	var row: URL?
	var height: CGFloat = 0
	var folder: URL?

	private func target(_ info: DropInfo) -> MovementTarget {
		if let folder { return .folder(folder) }
		if let row { return drag.rowTarget(row, y: info.location.y, height: height) }
		return .unavailable
	}

	func validateDrop(info: DropInfo) -> Bool { drag.source != nil }

	func dropEntered(info: DropInfo) { drag.hover(target(info)) }

	func dropUpdated(info: DropInfo) -> DropProposal? {
		DropProposal(operation: drag.hover(target(info)) ? .move : .forbidden)
	}

	func dropExited(info: DropInfo) { drag.exit(row ?? folder) }

	func performDrop(info: DropInfo) -> Bool { drag.drop(target(info)) }
}
