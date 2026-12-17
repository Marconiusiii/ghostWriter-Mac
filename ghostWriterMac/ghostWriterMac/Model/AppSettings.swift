import SwiftUI

enum FileListField: String, CaseIterable {
    case creation = "Creation Dates"
    case modified = "Modified Dates"
    case compilation = "Compilation Status"
    case pinned = "Pinned Status"
    case cloud = "iCloud Status"
    case folder = "Folder"
    case size = "File Size"
    case language = "Document Language"
    case opened = "Last Opened"
}

enum RenderLocation: String {
    case window, split
}

@Observable final class AppSettings {
    private(set) var fileListFields: Set<FileListField>

    func setFileListField(_ field: FileListField, visible: Bool) {
        if visible { fileListFields.insert(field) }
        else { fileListFields.remove(field) }
        defaults.set(fileListFields.map(\.rawValue), forKey: "fileListFields")
    }

    var documentOpening: DocumentOpeningPreference {
        didSet { defaults.set(documentOpening.rawValue, forKey: "documentOpening") }
    }
    var appearance: AppearanceMode {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            appearance.apply()
        }
    }
    var defaultStyle: DocumentStyle {
        didSet {
            if let data = try? PropertyListEncoder().encode(defaultStyle) {
                defaults.set(data, forKey: "defaultDocumentStyle")
            }
        }
    }
    var renderLocation: RenderLocation {
        didSet { defaults.set(renderLocation.rawValue, forKey: "renderLocation") }
    }
    var liveRendering: Bool {
        didSet { defaults.set(liveRendering, forKey: "liveRendering") }
    }
    var renderSound: Bool {
        didSet { defaults.set(renderSound, forKey: "renderSound") }
    }
    var renderZoom: Int {
        didSet { defaults.set(renderZoom, forKey: "renderZoom") }
    }
    var zoom: Int {
        didSet { defaults.set(zoom, forKey: "textZoom") }
    }
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaultStyle = defaults.data(forKey: "defaultDocumentStyle").flatMap {
            try? PropertyListDecoder().decode(DocumentStyle.self, from: $0)
        } ?? .ghostWriter
        renderLocation = RenderLocation(rawValue: defaults.string(forKey: "renderLocation") ?? "") ?? .window
        liveRendering = defaults.bool(forKey: "liveRendering")
        renderSound = defaults.object(forKey: "renderSound") as? Bool ?? true
        let renderSize = defaults.integer(forKey: "renderZoom")
        renderZoom = TextZoom.levels.contains(renderSize) ? renderSize : TextZoom.standard
        if let savedFields = defaults.stringArray(forKey: "fileListFields") {
            fileListFields = Set(savedFields.compactMap(FileListField.init(rawValue:)))
        } else {
            fileListFields = Set(FileListField.allCases)
        }
        documentOpening = DocumentOpeningPreference(rawValue: defaults.string(forKey: "documentOpening") ?? "") ?? .windows
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        let saved = defaults.integer(forKey: "textZoom")
        zoom = TextZoom.levels.contains(saved) ? saved : TextZoom.standard
    }
}
