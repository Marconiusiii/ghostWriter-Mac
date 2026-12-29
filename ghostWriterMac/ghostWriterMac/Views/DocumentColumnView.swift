import AppKit
import SwiftUI

struct DocumentColumnView: View {
	let store: DocumentStore

	var body: some View {
		if #available(macOS 14.4, *) {
			ColumnBrowserView(store: store)
		} else {
			ColumnBrowserView(store: store)
				.contextMenu { LibraryContextActions(store: store, urls: store.selection) }
		}
	}
}

private struct ColumnBrowserView: NSViewRepresentable {
	let store: DocumentStore
	@Environment(AppSettings.self) private var settings

	func makeNSView(context: Context) -> LibraryBrowser {
		LibraryBrowser(store: store)
	}

	func updateNSView(_ browser: LibraryBrowser, context: Context) {
		browser.update(fields: settings.fileListFields)
	}
}

// Keep AppKit's column selection, type selection, keyboard traversal and
// disclosure. The store remains the authority for folder contents and order.
final class LibraryBrowser: NSBrowser, NSBrowserDelegate {
	private let store: DocumentStore
	private var rows: [URL: [URL]] = [:]
	private var fields: Set<FileListField> = []
	private var updating = false
	private var drag: DocumentDrag { store.documentDrag }

	init(store: DocumentStore) {
		self.store = store
		super.init(frame: .zero)
		delegate = self
		allowsMultipleSelection = true
		allowsBranchSelection = true
		allowsEmptySelection = true
		allowsTypeSelect = true
		sendsActionOnArrowKeys = true
		isTitled = true
		hasHorizontalScroller = true
		autohidesScroller = true
		columnResizingType = .userColumnResizing
		minColumnWidth = GhostSize.referenceTopicMinimum
		setDefaultColumnWidth(GhostSize.sidebar)
		rowHeight = GhostSize.icon
		backgroundColor = NSColor(resource: .panelBackground)
		setAccessibilityLabel("Documents")
		target = self
		action = #selector(selectionChanged)
		doubleAction = #selector(openSelection)
		registerForDraggedTypes([Self.movementType])
		setDraggingSourceOperationMask(.move, forLocal: true)
		setDraggingSourceOperationMask([], forLocal: false)
	}

	required init?(coder: NSCoder) { nil }

	func update(fields: Set<FileListField>) {
		let path = store.columnPath
		guard !path.isEmpty else { return }
		var next: [URL: [URL]] = [:]
		for folder in path {
			next[folder] = folder == store.directory ? store.visible : store.children(in: folder)
		}
		if let folder = store.selected, folder.hasDirectoryPath {
			next[folder] = store.children(in: folder)
		}
		let changed = next.contains { rows[$0.key] != $0.value } || self.fields != fields
		let column = path.count - 1
		let active = store.visible
		let indexes = IndexSet(active.indices.filter { store.selection.contains(active[$0]) })
		updating = true
		defer { updating = false }
		rows = next
		self.fields = fields
		if changed || !isLoaded { loadColumnZero() }
		for (level, folder) in path.dropFirst().enumerated() {
			guard let row = rows[path[level]]?.firstIndex(of: folder) else { return }
			if selectedRowIndexes(inColumn: level) != IndexSet(integer: row) {
				selectRow(row, inColumn: level)
			}
		}
		if selectedRowIndexes(inColumn: column) ?? [] != indexes {
			selectRowIndexes(indexes, inColumn: column)
		}
		if let row = indexes.first { scrollRowToVisible(row, inColumn: column) }
		scrollColumnToVisible(lastColumn)
	}

	private func children(_ item: Any?) -> [URL] {
		let parent = item as? URL ?? store.root
		if let known = rows[parent] { return known }
		let files = store.children(in: parent)
		rows[parent] = files
		return files
	}

	func browser(_ browser: NSBrowser, numberOfChildrenOfItem item: Any?) -> Int {
		children(item).count
	}

	func browser(_ browser: NSBrowser, child index: Int, ofItem item: Any?) -> Any {
		children(item)[index] as NSURL
	}

	func browser(_ browser: NSBrowser, isLeafItem item: Any?) -> Bool {
		(item as? URL)?.hasDirectoryPath == false
	}

	func browser(_ browser: NSBrowser, objectValueForItem item: Any?) -> Any? {
		(item as? URL)?.libraryTitle
	}

	func browser(_ sender: NSBrowser, titleOfColumn column: Int) -> String? {
		(parentForItems(inColumn: column) as? URL)?.libraryTitle ?? store.storage.name
	}

	func browser(_ sender: NSBrowser, willDisplayCell cell: Any, atRow row: Int, column: Int) {
		let files = children(parentForItems(inColumn: column))
		guard let cell = cell as? NSBrowserCell, files.indices.contains(row) else { return }
		let url = files[row]
		cell.image = NSImage(systemSymbolName: url.hasDirectoryPath ? "folder" : "doc.text", accessibilityDescription: nil)
		if !url.hasDirectoryPath {
			let label = DocumentRowPresentation(document: store.document(for: url), details: store.metadata.details(for: url),
				folder: nil, fields: fields).accessibilityLabel
			cell.setAccessibilityLabel(label)
		} else {
			cell.setAccessibilityLabel(nil)
		}
	}

	@objc private func selectionChanged() {
		guard !updating else { return }
		let column = selectedColumn
		guard column >= 0 else {
			store.select(nil)
			return
		}
		let parent = parentForItems(inColumn: column) as? URL ?? store.root
		let urls = (selectedRowIndexes(inColumn: column) ?? []).compactMap { item(atRow: $0, inColumn: column) as? URL }
		store.selectColumn(parent, items: urls)
	}

	@objc private func openSelection() {
		store.openItems(store.orderedItems(store.selection))
	}

	@objc func copy(_ sender: Any?) {
		store.clipboard.copy(store.orderedItems(store.selection), from: store)
	}

	@objc func paste(_ sender: Any?) {
		store.clipboard.paste(into: store.directory, in: store, moving: false)
	}

	override func keyDown(with event: NSEvent) {
		let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
		switch event.specialKey {
		case .upArrow where flags == .command:
			_ = store.openParent()
		case .downArrow where flags == .command:
			if !event.isARepeat { openSelection() }
		case .upArrow, .downArrow:
			if flags == [.control, .command], drag.source == nil {
				store.moveSelection(store.orderedItems(store.selection), step: event.specialKey == .upArrow ? .up : .down)
			} else {
				super.keyDown(with: event)
			}
		default:
			if flags.isEmpty, event.charactersIgnoringModifiers == "\r", let url = store.selected {
				store.sheet = .rename(url)
			} else {
				super.keyDown(with: event)
			}
		}
	}

	override func menu(for event: NSEvent) -> NSMenu? {
		var row = -1, column = -1
		if event.type == .rightMouseDown || event.type == .leftMouseDown,
			getRow(&row, column: &column, for: convert(event.locationInWindow, from: nil)),
			let url = item(atRow: row, inColumn: column) as? URL, !store.selection.contains(url) {
			selectRow(row, inColumn: column)
			selectionChanged()
		}
		if #available(macOS 14.4, *) {
			return NSHostingMenu(rootView: LibraryContextActions(store: store, urls: store.selection))
		}
		return super.menu(for: event)
	}
}

extension LibraryBrowser {
	private static let movementType = NSPasteboard.PasteboardType("com.marconius.ghostwriter.library-move")

	func browser(_ browser: NSBrowser, writeRowsWith rowIndexes: IndexSet, inColumn column: Int,
				 to pasteboard: NSPasteboard) -> Bool {
		let items = rowIndexes.compactMap { item(atRow: $0, inColumn: column) as? URL }
		guard let first = items.first, items.count == rowIndexes.count else { return false }
		let token = drag.beginColumnDrag(first, items: items, in: store)
		pasteboard.clearContents()
		// Only a transient identity is shared with the native drag session.
		let payload = NSPasteboardItem()
		payload.setString(token.uuidString, forType: Self.movementType)
		payload.setString(token.uuidString, forType: .string)
		guard pasteboard.writeObjects([payload]) else {
			drag.cancel()
			return false
		}
		return drag.source == first
	}

	private func destination(_ info: NSDraggingInfo, row: Int, column: Int, operation: NSBrowser.DropOperation) -> MovementTarget? {
		guard let token = drag.id, info.draggingPasteboard.string(forType: Self.movementType) == token.uuidString,
			column >= 0, column <= lastColumn else { return nil }
		let parent = parentForItems(inColumn: column) as? URL ?? store.root
		return drag.columnTarget(parent: parent, rows: children(parent), row: row, above: operation == .above)
	}

	func browser(_ browser: NSBrowser, validateDrop info: NSDraggingInfo, proposedRow row: UnsafeMutablePointer<Int>,
				 column: UnsafeMutablePointer<Int>, dropOperation operation: UnsafeMutablePointer<NSBrowser.DropOperation>) -> NSDragOperation {
		guard let target = destination(info, row: row.pointee, column: column.pointee, operation: operation.pointee)
			else { return [] }
		return drag.hover(target) ? .move : []
	}

	func browser(_ browser: NSBrowser, acceptDrop info: NSDraggingInfo, atRow row: Int, column: Int,
				 dropOperation operation: NSBrowser.DropOperation) -> Bool {
		guard let target = destination(info, row: row, column: column, operation: operation) else { return false }
		return drag.drop(target)
	}

	@available(macOS 27, *)
	func browser(_ browser: NSBrowser, draggingSession session: NSDraggingSession,
				 endedAt screenPoint: NSPoint, operation: NSDragOperation) {
		if drag.id != nil { drag.cancel() }
	}
}
