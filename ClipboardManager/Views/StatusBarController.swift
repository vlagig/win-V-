import AppKit

/// Іконка в рядку меню та її меню.
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let panelController: PanelController
    private let settingsWindow: SettingsWindowController
    private let accessibilityWindow: AccessibilityWindowController
    private let store: HistoryStore
    private let settings: SettingsStore

    private let menu = NSMenu()
    private let openItem = NSMenuItem()
    private let launchAtLoginItem = NSMenuItem()
    private let accessibilityItem = NSMenuItem()
    private let clearItem = NSMenuItem()

    init(
        panelController: PanelController,
        settingsWindow: SettingsWindowController,
        accessibilityWindow: AccessibilityWindowController,
        store: HistoryStore,
        settings: SettingsStore
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.panelController = panelController
        self.settingsWindow = settingsWindow
        self.accessibilityWindow = accessibilityWindow
        self.store = store
        self.settings = settings
        super.init()
        configureButton()
        buildMenu()
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        if let frog = Bundle.main.image(forResource: "StatusIcon") {
            // Кольорова іконка-жабка (не template, щоб зберегти кольори).
            frog.size = NSSize(width: 18, height: 18)
            frog.isTemplate = false
            button.image = frog
        } else {
            let image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: AppInfo.name)
            image?.isTemplate = true
            button.image = image
        }
        button.imageScaling = .scaleProportionallyDown
        button.toolTip = AppInfo.name
    }

    private func buildMenu() {
        menu.delegate = self
        menu.autoenablesItems = false

        openItem.target = self
        openItem.action = #selector(openHistory)
        menu.addItem(openItem)

        menu.addItem(.separator())

        launchAtLoginItem.title = "Запускати при вході в систему"
        launchAtLoginItem.target = self
        launchAtLoginItem.action = #selector(toggleLaunchAtLogin)
        menu.addItem(launchAtLoginItem)

        accessibilityItem.target = self
        accessibilityItem.action = #selector(openAccessibility)
        menu.addItem(accessibilityItem)

        let settingsItem = NSMenuItem(title: "Налаштування…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        clearItem.title = "Очистити історію (крім закріплених)"
        clearItem.target = self
        clearItem.action = #selector(clearHistory)
        menu.addItem(clearItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Вийти", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    // MARK: - NSMenuDelegate

    /// Оновлюємо стани пунктів перед кожним відкриттям меню.
    func menuNeedsUpdate(_ menu: NSMenu) {
        openItem.title = "Показати історію  (\(settings.hotKey.displayString))"

        launchAtLoginItem.state = (LaunchAtLoginService.isEnabled || LaunchAtLoginService.requiresApproval) ? .on : .off

        if AccessibilityService.isTrusted {
            accessibilityItem.title = "Універсальний доступ: надано ✓"
            accessibilityItem.isEnabled = false
        } else {
            accessibilityItem.title = "Надати «Універсальний доступ»…"
            accessibilityItem.isEnabled = true
        }

        clearItem.isEnabled = store.hasUnpinnedItems
    }

    // MARK: - Дії

    @objc private func openHistory() {
        // Даємо меню закритися, щоб фокус повернувся в попередній застосунок.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.panelController.show()
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let enable = !(LaunchAtLoginService.isEnabled || LaunchAtLoginService.requiresApproval)
        do {
            try LaunchAtLoginService.setEnabled(enable)
            if enable && LaunchAtLoginService.requiresApproval {
                LaunchAtLoginService.openLoginItemsSettings()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Не вдалося змінити автозапуск"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func openAccessibility() {
        accessibilityWindow.show()
    }

    @objc private func openSettings() {
        settingsWindow.show()
    }

    @objc private func clearHistory() {
        store.clearUnpinned()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
