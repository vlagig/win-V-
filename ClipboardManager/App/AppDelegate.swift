import AppKit
import Combine

/// Збирає всі сервіси разом і запускає фонову роботу.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = SettingsStore.shared
    private var store: HistoryStore!
    private var monitor: ClipboardMonitor!
    private var screenshotWatcher: ScreenshotWatcher!
    private var pasteService: PasteService!
    private var panelViewModel: PanelViewModel!
    private var panelController: PanelController!
    private var statusBarController: StatusBarController!
    private var settingsWindow: SettingsWindowController!
    private let accessibilityWindow = AccessibilityWindowController()

    private var cancellables = Set<AnyCancellable>()
    private var lastRegisteredHotKey: HotKeyCombo?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Дублюємо LSUIElement: без іконки в Dock.
        NSApp.setActivationPolicy(.accessory)

        // 1. Історія + монітор буфера
        store = HistoryStore(
            maxUnpinnedItems: settings.historyLimit,
            maxImageStorageBytes: settings.maxImageStorageBytes
        )
        monitor = ClipboardMonitor(store: store)
        monitor.start()

        // Скріншоти, що зберігаються у файл (⇧⌘3 / ⇧⌘4 / ⇧⌘5)
        monitor.onFileUnreadable = { [weak self] url in
            self?.showFolderAccessAlert(for: url)
        }
        screenshotWatcher = ScreenshotWatcher(monitor: monitor)
        screenshotWatcher.copyToPasteboard = settings.copyScreenshotsToPasteboard
        if settings.captureScreenshotFiles {
            screenshotWatcher.start()
        }

        // 2. Вставка
        pasteService = PasteService(monitor: monitor, store: store)
        pasteService.onAccessibilityMissing = { [weak self] in
            self?.accessibilityWindow.show()
        }

        // 3. Вікно історії
        panelViewModel = PanelViewModel(store: store, settings: settings)
        panelController = PanelController(viewModel: panelViewModel, settings: settings)
        panelViewModel.onOpenSettings = { [weak self] in
            self?.panelController.hide()
            self?.settingsWindow.show()
        }
        panelViewModel.onPaste = { [weak self] item in
            guard let self else { return }
            let target = self.panelController.previousApp
            self.panelController.hide()          // orderOut — миттєво
            self.pasteService.paste(item, into: target)
        }

        // 4. Глобальна гаряча клавіша
        HotKeyManager.shared.onHotKey = { [weak self] in
            self?.panelController.toggle()
        }
        applyHotKey(settings.hotKey)
        bindSettings()

        // 5. Рядок меню + вікна
        settingsWindow = SettingsWindowController(settings: settings, store: store)
        statusBarController = StatusBarController(
            panelController: panelController,
            settingsWindow: settingsWindow,
            accessibilityWindow: accessibilityWindow,
            store: store,
            settings: settings
        )

        // 6. Автозапуск — вмикаємо при першому запуску (далі керується з меню).
        configureLaunchAtLoginOnFirstRun()

        // 7. Перевірка прав Accessibility.
        if !AccessibilityService.isTrusted {
            accessibilityWindow.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
        screenshotWatcher?.stop()
        store?.saveNow()
        HotKeyManager.shared.unregister()
    }

    /// Повторний запуск застосунку (наприклад, подвійний клік у Finder) — показати налаштування.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow?.show()
        return false
    }

    // MARK: - Налаштування

    private func bindSettings() {
        settings.$hotKey
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] combo in
                self?.applyHotKey(combo)
            }
            .store(in: &cancellables)

        settings.$historyLimit
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] limit in
                self?.store.maxUnpinnedItems = limit
            }
            .store(in: &cancellables)

        settings.$maxImageStorageMB
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] megabytes in
                self?.store.maxImageStorageBytes = megabytes * 1024 * 1024
            }
            .store(in: &cancellables)

        settings.$copyScreenshotsToPasteboard
            .dropFirst()
            .sink { [weak self] enabled in
                self?.screenshotWatcher.copyToPasteboard = enabled
            }
            .store(in: &cancellables)

        settings.$captureScreenshotFiles
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] enabled in
                if enabled {
                    self?.screenshotWatcher.start()
                } else {
                    self?.screenshotWatcher.stop()
                }
            }
            .store(in: &cancellables)
    }

    private func applyHotKey(_ combo: HotKeyCombo) {
        if HotKeyManager.shared.register(combo) {
            lastRegisteredHotKey = combo
            return
        }

        // Комбінацію зайнято іншим застосунком — повертаємо попередню.
        let alert = NSAlert()
        alert.messageText = "Не вдалося зареєструвати \(combo.displayString)"
        alert.informativeText = "Ця комбінація вже використовується системою або іншим застосунком. Оберіть іншу."
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()

        let fallback = lastRegisteredHotKey ?? .defaultCombo
        if fallback != combo {
            DispatchQueue.main.async { [weak self] in
                self?.settings.hotKey = fallback
            }
        }
    }

    private var didShowFolderAccessAlert = false

    /// Пояснення, якщо macOS не дає прочитати скріншот (немає доступу до папки).
    private func showFolderAccessAlert(for url: URL) {
        guard !didShowFolderAccessAlert else { return }
        didShowFolderAccessAlert = true

        let folderName = FileManager.default.displayName(atPath: url.deletingLastPathComponent().path)
        let alert = NSAlert()
        alert.messageText = "Немає доступу до папки «\(folderName)»"
        alert.informativeText = "Скріншоти зберігаються в цю папку, але macOS не дозволяє VLAGIG CLIPBOARD їх читати.\n\nВідкрийте «Конфіденційність і безпека → Файли й папки», увімкніть для VLAGIG CLIPBOARD папку «\(folderName)» — скріншот з'явиться в історії автоматично.\n\nАбо робіть скріншоти одразу в буфер: ⌃⇧⌘4."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Відкрити налаштування")
        alert.addButton(withTitle: "Пізніше")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(settingsURL)
        }
    }

    private func configureLaunchAtLoginOnFirstRun() {
        guard !settings.didConfigureLaunchAtLogin else { return }
        settings.didConfigureLaunchAtLogin = true
        try? LaunchAtLoginService.setEnabled(true)
    }
}
