import SwiftUI

@Observable final class AppSettings {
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
        documentOpening = DocumentOpeningPreference(rawValue: defaults.string(forKey: "documentOpening") ?? "") ?? .windows
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        let saved = defaults.integer(forKey: "textZoom")
        zoom = TextZoom.levels.contains(saved) ? saved : TextZoom.standard
    }
}
