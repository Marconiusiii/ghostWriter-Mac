import SwiftUI

struct EditorColorSettingsView: View {
    let dark: Bool
    @State private var colors: WritingColors
    let save: (WritingColors) -> Void

    init(dark: Bool, colors: WritingColors, save: @escaping (WritingColors) -> Void) {
        self.dark = dark
        _colors = State(initialValue: colors)
        self.save = save
    }

    private func binding(_ path: WritableKeyPath<WritingColors, WritingColor>) -> Binding<Color> {
        Binding(get: { Color(nsColor: colors[keyPath: path].color) },
                set: { colors[keyPath: path] = WritingColor(NSColor($0)) })
    }

    var body: some View {
        let title = dark ? String(localized: "Dark Mode Colors") : String(localized: "Light Mode Colors")
        let ratio = colors.text.contrast(with: colors.background)
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text(title).ghostHeading()
            ColorPicker("Text Color", selection: binding(\.text), supportsOpacity: false)
            ColorPicker("Background Color", selection: binding(\.background), supportsOpacity: false)
            ColorPicker("Insertion Point Color", selection: binding(\.insertion), supportsOpacity: false)
            Text("The quick brown fox jumps over the lazy dog.")
                .font(Font(GhostType.syntax))
                .foregroundStyle(Color(nsColor: colors.text.color))
                .padding(GhostSpace.row)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: colors.background.color))
            Text("Text contrast: \(ratio.formatted(.number.precision(.fractionLength(2)))):1")
            if ratio < 4.5 {
                Text("Low text contrast. Choose colors with at least 4.5:1 contrast.")
            }
            if colors.insertion.contrast(with: colors.background) < 3 {
                Text("Low insertion point contrast. Choose a color with at least 3:1 contrast.")
            }
            SheetButtons(action: String(localized: "Done")) { save(colors) }
        }
        .frame(width: GhostSize.settings)
        .ghostSheet(title)
    }
}
