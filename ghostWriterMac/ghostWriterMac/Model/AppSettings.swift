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
    var zoom: Int {
        didSet { defaults.set(zoom, forKey: "textZoom") }
    }
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
