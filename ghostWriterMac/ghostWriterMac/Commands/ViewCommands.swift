import SwiftUI

struct ViewCommands: Commands {
    @Bindable var settings: AppSettings
    let editors: EditorWindowManager
    private var unavailable: Bool { editors.active == nil || editors.active?.sheet != nil }

    private var zoomBinding: Binding<Int> {
        editors.renderFocused ? $settings.renderZoom : $settings.zoom
    }
    private var zoom: Int {
        get { zoomBinding.wrappedValue }
        nonmutating set { zoomBinding.wrappedValue = newValue }
    }

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Divider()
            Button(settings.statusBarEnabled ? "Hide Status Bar" : "Show Status Bar") {
                settings.statusBarEnabled.toggle()
            }
            .keyboardShortcut("/")
            .disabled(unavailable || editors.renderActive)
            Button("Read Status Bar") {
                guard let session = editors.active, let window = NSApp.keyWindow else { return }
                session.status.configure(visible: settings.statusBarEnabled, options: settings.statusOptions)
                session.status.read { [weak session, weak window, weak manager = editors] message in
                    // Let AppKit finish processing the menu command before posting speech.
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) {
                        guard let session, let window, window.isKeyWindow,
                              manager?.active === session, session.sheet == nil,
                              !session.closed, manager?.renderActive == false else { return }
                        EditorAnnouncements.status(message, in: window)
                    }
                }
            }
            .keyboardShortcut("/", modifiers: [.command, .option])
            .disabled(unavailable || editors.renderActive)
            Divider()
            Button("Document Outline") { editors.insertion?.showOutline() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(editors.insertion == nil)
            Button("Jump to Line...") { editors.insertion?.showJumpToLine() }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(editors.insertion == nil)
            Button("Next Heading") { editors.insertion?.moveHeading(.next) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(editors.insertion == nil)
            Button("Previous Heading") { editors.insertion?.moveHeading(.previous) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(editors.insertion == nil)
            Divider()
            Button(editors.splitActive ? "Hide Split View" : "Show Split View") {
                editors.toggleSplit()
            }
            .keyboardShortcut("r", modifiers: [.command, .option])
            .disabled(unavailable)
            if editors.splitActive {
                Button("Move Focus to Render View") { editors.focusRender() }
                    .disabled(unavailable || editors.renderFocused || editors.active?.render.page == nil)
            }
            Button(editors.splitActive ? "Move Focus to Markdown Editor" : "Show Editor") { editors.showEditor() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(unavailable || !editors.renderFocused)
            Button("Render") {
                editors.active?.renderDocument(store: editors.store, settings: settings)
            }
            .keyboardShortcut("r")
            .disabled(unavailable)
            if let session = editors.active {
                Menu("Document Style") {
                    DocumentStylePicker(title: "Document Style", style: Binding(
                        get: { editors.store.metadata.details(for: session.url).style },
                        set: { editors.store.metadata.setStyle($0, for: session.url) }
                    ), inherited: settings.defaultStyle) { session.render.error = $0 }
                    .pickerStyle(.inline)
                }
                .disabled(unavailable)
            }
            Divider()
            Button("Zoom In") { zoom = TextZoom.step(zoom, by: 1) }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(unavailable || zoom == TextZoom.levels.last)
            Button("Zoom Out") { zoom = TextZoom.step(zoom, by: -1) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(unavailable || zoom == TextZoom.levels.first)
            Button("Actual Size") { zoom = TextZoom.standard }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(unavailable)
            Menu("Text Zoom") {
                Button("Increase Text Size") { zoom = TextZoom.step(zoom, by: 1) }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(zoom == TextZoom.levels.last)
                Divider()
                Picker("Text Zoom", selection: zoomBinding) {
                    ForEach(TextZoom.levels, id: \.self) { percent in
                        Text("\(percent)%").tag(percent)
                    }
                }
                .pickerStyle(.inline)
            }
            .disabled(unavailable)
        }
    }
}
