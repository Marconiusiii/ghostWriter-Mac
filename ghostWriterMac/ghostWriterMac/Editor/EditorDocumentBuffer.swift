import Foundation
import Observation

@Observable final class EditorDocumentBuffer {
	var location: EditorDocumentLocation
	@ObservationIgnored var text: String
	@ObservationIgnored var selection: NSRange
	@ObservationIgnored var dirty = false
	@ObservationIgnored private var saved: Data
	// Read AppKit's text once per save instead of bridging the manuscript
	// to a Swift String on every keystroke.
	@ObservationIgnored var readText: (() -> String?)?

	init(location: EditorDocumentLocation, position: Int, text: String) throws {
		self.location = location
		guard let url = location.url else {
			self.text = text
			saved = Data()
			selection = NSRange(location: 0, length: 0)
			dirty = !text.isEmpty
			return
		}
		let data = try CoordinatedFileAccess.read(url)
		guard let source = String(data: data, encoding: .utf8) else {
			throw CocoaError(.fileReadInapplicableStringEncoding)
		}
		saved = data
		self.text = source
		let start = source.prefix(max(0, position)).utf16.count
		selection = NSRange(location: start, length: 0)
	}

	var currentText: String { readText?() ?? text }

	var exportData: Data {
		dirty ? Data(currentText.utf8) : saved
	}

	var position: Int {
		let units = text.utf16
		let offset = units.index(units.startIndex, offsetBy: min(selection.location, units.count))
		return text[..<offset].count
	}

	func writeCopy(to destination: URL) throws {
		let current = currentText
		let data = Data(current.utf8)
		try CoordinatedFileAccess.write(destination) { try data.write(to: $0, options: .withoutOverwriting) }
		adoptFile(.library(destination), text: current)
	}

	func adoptFile(_ location: EditorDocumentLocation, text: String) {
		self.text = text
		saved = Data(text.utf8)
		self.location = location
		dirty = false
	}

	func differsFromSaved(_ data: Data) -> Bool { data != saved }

	func save() throws {
		guard dirty else { return }
		guard let url = location.url else { throw CocoaError(.fileWriteUnknown) }
		if let current = readText?() { text = current }
		saved = try CoordinatedFileAccess.save(text, replacing: saved, at: url)
		dirty = false
	}
}
