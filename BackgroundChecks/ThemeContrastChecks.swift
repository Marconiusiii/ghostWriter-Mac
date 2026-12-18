import AppKit

enum ThemeContrastChecks {
    struct Catalog: Decodable {
        struct Variant: Decodable {
            struct Value: Decodable { let components: [String: String] }
            let color: Value
            let appearances: [[String: String]]?
        }
        let colors: [Variant]
    }

    static func run() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        var tests = 0
        var minimumText = Double.infinity
        var minimumBoundary = Double.infinity
        for dark in [false, true] {
            for high in [false, true] {
                var values = ["White": 1.0]
                func luminance(_ name: String) throws -> Double {
                    if let cached = values[name] { return cached }
                    let url = directory.appendingPathComponent("\(name).colorset/Contents.json")
                    let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
                    guard let variant = catalog.colors.first(where: { variant in
                        let modes = variant.appearances?.compactMap { $0["value"] } ?? []
                        return modes.contains("dark") == dark && modes.contains("high") == high
                    }) else { preconditionFailure("Missing variant for \(name)") }
                    let components = variant.color.components
                    try verify(Double(components["alpha"]!) == 1)
                    func channel(_ key: String) -> Double {
                        let c = Double(Int(components[key]!.dropFirst(2), radix: 16)!) / 255
                        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
                    }
                    let result = 0.2126 * channel("red") + 0.7152 * channel("green") + 0.0722 * channel("blue")
                    values[name] = result
                    return result
                }
                func check(_ a: String, _ b: String, _ minimum: Double) throws {
                    let x = try luminance(a), y = try luminance(b)
                    let ratio = (max(x, y) + 0.05) / (min(x, y) + 0.05)
                    try verify(ratio >= minimum, "\(a) on \(b) has contrast \(ratio)")
                    if minimum == 3 { minimumBoundary = min(minimumBoundary, ratio) }
                    else { minimumText = min(minimumText, ratio) }
                    tests += 1
                }
                try check("White", "ControlFill", 4.5)
                for theme in ["Parchment", "Forest", "Midnight", "HighContrast"] {
                    try check(theme + "Text", theme + "Background", 4.5)
                    try check(theme + "Insertion", theme + "Background", 3)
                }
                let surfaces = ["PageBackground", "PanelBackground", "EditorBackground"]
                for surface in surfaces + ["AccentSoft", "CodeBackground"] {
                    for color in ["GhostText", "GhostMuted", "GhostLink", "GhostAccent"] {
                        try check(color, surface, 4.5)
                    }
                }
                for surface in surfaces {
                    for color in ["GhostBorder", "ControlFill", "GhostFocus"] {
                        try check(color, surface, 3)
                    }
                }
            }
        }
        try editorPreferences()
        print(String(format: "%d contrast checks passed. Minimum text %.2f, boundary %.2f", tests, minimumText, minimumBoundary))
    }

    private static func editorPreferences() throws {
        let suite = "ghostWriter-Appearance-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        try verify(settings.editorAppearance == EditorAppearance())
        let black = WritingColor(.black)
        let white = WritingColor(.white)
        try verify(abs(black.contrast(with: white) - 21) < 0.001)
        try verify(white.contrast(with: white) == 1)
        settings.zoom = 150
        settings.renderZoom = 200
        var preferences = EditorAppearance()
        preferences.font = .custom
        preferences.customFontName = "Menlo-Bold"
        preferences.pointSize = 16.5
        preferences.light.theme = .custom
        preferences.light.custom = WritingColors(text: black, background: white, insertion: black)
        preferences.dark.theme = .forest
        preferences.dark.custom = WritingColors(text: white, background: black, insertion: white)
        settings.editorAppearance = preferences
        let restored = AppSettings(defaults: defaults)
        try verify(restored.editorAppearance == preferences)
        restored.editorAppearance = EditorAppearance()
        let reset = AppSettings(defaults: defaults)
        try verify(reset.editorAppearance == EditorAppearance())
        try verify(reset.zoom == 150 && reset.renderZoom == 200 && reset.appearance == .system)
    }
}
