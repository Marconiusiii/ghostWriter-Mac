import SwiftUI

@Observable final class AppSettings {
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
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        let saved = defaults.integer(forKey: "textZoom")
        zoom = TextZoom.levels.contains(saved) ? saved : TextZoom.standard
    }
}
