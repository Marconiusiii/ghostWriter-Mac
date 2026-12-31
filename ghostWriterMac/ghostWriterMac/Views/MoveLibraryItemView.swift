import SwiftUI

struct MoveLibraryItemView: View {
	let store: DocumentStore
	let urls: [URL]
	private var single: URL? { urls.count == 1 ? urls.first : nil }
	@State private var destination: URL?
	@State private var position = ""

	private var options: [URL] {
		store.directories.filter { folder in
			!urls.contains { folder.pathComponents.starts(with: $0.pathComponents) }
		}
	}

	var body: some View {
		let order = single.flatMap { url in destination.flatMap { store.order(for: url, destination: $0) } }
		let number = Int(position)
		let valid = order.map { order in number.map { (1...order.count).contains($0) } ?? false } ?? true
		let changed = urls.contains { destination?.path != $0.deletingLastPathComponent().path } ||
			(order != nil && order?.current.map { $0 + 1 } != number)
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text(single.map { "Move \($0.libraryTitle)" } ?? "Move \(urls.count) Items").ghostHeading()
			Picker("Folder", selection: $destination) {
				Text("Choose Folder").tag(nil as URL?)
				ForEach(options, id: \.self) { folder in
					Text(verbatim: store.folderName(folder)).tag(Optional(folder))
				}
			}
			.ghostControl()
			if let order {
				HStack {
					LabeledContent("Position") {
						TextField("Position", text: $position)
							.ghostField()
							.frame(maxWidth: 100)
					}
					Text("of \(order.count)")
				}
				if !valid {
					Text(order.count == 1 ? "Enter 1." : "Enter a number from 1 to \(order.count).")
				}
			}
			SheetButtons(action: String(localized: "Move"), enabled: destination != nil && valid && changed) {
				if let destination {
					if let single {
						store.moveItem(single, into: destination, position: order == nil ? nil : number)
					} else {
						store.transfer(urls, operation: .move(destination))
					}
				}
			}
		}
		.ghostSheet(String(localized: "Move To"))
		.onAppear { if let single { destination = options.first { $0.path == single.deletingLastPathComponent().path } } }
		.onChange(of: destination) { _, folder in
			if let single, let folder, let order = store.order(for: single, destination: folder) {
				position = String(order.current.map { $0 + 1 } ?? order.count)
			} else {
				position = ""
			}
		}
	}
}
