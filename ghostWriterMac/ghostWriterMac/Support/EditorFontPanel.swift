import AppKit

@MainActor final class EditorFontPanel: NSObject, NSFontChanging {
    private weak var settings: AppSettings?
    private weak var previousTarget: AnyObject?
    private weak var owner: NSWindow?

    func show(for settings: AppSettings) {
        let manager = NSFontManager.shared
        if self.settings == nil {
            self.settings = settings
            owner = NSApp.mainWindow
            previousTarget = manager.target
            manager.target = self
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(close), name: NSWindow.willCloseNotification, object: owner)
            center.addObserver(self, selector: #selector(finish), name: NSWindow.willCloseNotification,
                               object: NSFontPanel.shared)
            center.addObserver(self, selector: #selector(mainChanged), name: NSWindow.didBecomeMainNotification,
                               object: nil)
        }
        syncFont()
        manager.orderFrontFontPanel(nil)
    }

    func syncFont() {
        guard let settings else { return }
        let font = GhostType.editor(zoom: 100, appearance: settings.editorAppearance)
        NSFontManager.shared.setSelectedFont(font, isMultiple: false)
    }

    func validModesForFontPanel(_ fontPanel: NSFontPanel) -> NSFontPanel.ModeMask {
        [.face, .size, .collection]
    }

    func changeFont(_ sender: NSFontManager?) {
        guard let settings, let sender, settings.editorAppearance.font == .custom else { return }
        var appearance = settings.editorAppearance
        let font = sender.convert(GhostType.editor(zoom: 100, appearance: appearance))
        guard GhostSize.editorPointSizes.contains(font.pointSize) else {
            syncFont()
            return
        }
        appearance.customFontName = font.fontName
        appearance.pointSize = font.pointSize
        settings.editorAppearance = appearance
    }

    @objc private func mainChanged(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window !== owner, !(window is NSPanel) {
            close()
        }
    }

    @objc func close() {
        guard settings != nil else { return }
        finish()
        NSFontPanel.shared.close()
    }

    @objc private func finish() {
        NotificationCenter.default.removeObserver(self)
        let manager = NSFontManager.shared
        if manager.target === self { manager.target = previousTarget }
        settings = nil
        owner = nil
    }
}
