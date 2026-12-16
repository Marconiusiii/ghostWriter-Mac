import Foundation
import Observation

@Observable final class EditorDocumentBuffer {
    var url: URL
    @ObservationIgnored var text: String
    @ObservationIgnored var selection: NSRange
    @ObservationIgnored var dirty = false
    @ObservationIgnored private var saved: Data
    // Read AppKit's text once per save instead of bridging the manuscript
    // to a Swift String on every keystroke.
    @ObservationIgnored var readText: (() -> String?)?

    init(url: URL, position: Int) throws {
        self.url = url
        let data = try CoordinatedFileAccess.read(url)
        guard let source = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        saved = data
        text = source
        let start = source.prefix(max(0, position)).utf16.count
        selection = NSRange(location: start, length: 0)
    }

    var position: Int {
        let units = text.utf16
        let offset = units.index(units.startIndex, offsetBy: min(selection.location, units.count))
        return text[..<offset].count
    }

    func writeCopy(to destination: URL) throws {
        let current = readText?() ?? text
        let data = Data(current.utf8)
        try CoordinatedFileAccess.write(destination) { try data.write(to: $0, options: .withoutOverwriting) }
        text = current
        saved = data
        url = destination
        dirty = false
    }

    func differsFromSaved(_ data: Data) -> Bool { data != saved }

    func save() throws {
        guard dirty else { return }
        if let current = readText?() { text = current }
        saved = try CoordinatedFileAccess.save(text, replacing: saved, at: url)
        dirty = false
    }
}
