import SwiftUI

struct AboutView: View {
    @Environment(\.openWindow) private var openWindow

    @Environment(\.controlActiveState) private var state

    var body: some View {
        let bundle = Bundle.main
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "ghostWriter Markdown"
        VStack(spacing: GhostSpace.section) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: GhostSize.aboutIcon, height: GhostSize.aboutIcon)
                .accessibilityHidden(true)
            VStack(spacing: GhostSpace.small) {
                Text(verbatim: name).ghostHeading()
                if let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                   let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                    Text("Version \(version) (\(build))")
                }
                if let copyright = bundle.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String {
                    Text(verbatim: copyright)
                        .font(GhostType.detail)
                        .foregroundStyle(GhostPalette.secondary)
                }
            }
            Button("Support ghostWriter") { openWindow(id: ApplicationCommands.supportID) }
                .ghostSecondary()
        }
        .multilineTextAlignment(.center)
        .ghostInfoWindow()
        .onChange(of: state, initial: true) { _, state in
            if state == .key { NSApp.keyWindow?.isExcludedFromWindowsMenu = true }
        }
    }
}
