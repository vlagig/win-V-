import Foundation
import Combine

/// Налаштування користувача (зберігаються в UserDefaults).
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private enum Keys {
        static let hotKey = "settings.hotKey"
        static let historyLimit = "settings.historyLimit"
        static let positionNearCaret = "settings.positionNearCaret"
        static let didConfigureLaunchAtLogin = "settings.didConfigureLaunchAtLogin"
        static let maxImageStorageMB = "settings.maxImageStorageMB"
        static let captureScreenshotFiles = "settings.captureScreenshotFiles"
        static let copyScreenshotsToPasteboard = "settings.copyScreenshotsToPasteboard"
    }

    private let defaults: UserDefaults

    /// Глобальна гаряча клавіша (за замовчуванням ⌥V).
    @Published var hotKey: HotKeyCombo {
        didSet { saveHotKey() }
    }

    /// Скільки незакріплених записів тримати в історії.
    @Published var historyLimit: Int {
        didSet { defaults.set(historyLimit, forKey: Keys.historyLimit) }
    }

    /// Відкривати вікно біля текстового курсора (якщо застосунок його повідомляє через Accessibility),
    /// інакше — біля курсора миші.
    @Published var positionNearCaret: Bool {
        didSet { defaults.set(positionNearCaret, forKey: Keys.positionNearCaret) }
    }

    /// Скільки місця (МБ) можуть займати зображення історії.
    @Published var maxImageStorageMB: Int {
        didSet { defaults.set(maxImageStorageMB, forKey: Keys.maxImageStorageMB) }
    }

    /// Автоматично додавати в історію скріншоти, збережені у файл (⇧⌘3 / ⇧⌘4 / ⇧⌘5).
    @Published var captureScreenshotFiles: Bool {
        didSet { defaults.set(captureScreenshotFiles, forKey: Keys.captureScreenshotFiles) }
    }

    /// Новий скріншот одразу кладеться і в системний буфер обміну (як Win+Shift+S).
    @Published var copyScreenshotsToPasteboard: Bool {
        didSet { defaults.set(copyScreenshotsToPasteboard, forKey: Keys.copyScreenshotsToPasteboard) }
    }

    var maxImageStorageBytes: Int { maxImageStorageMB * 1024 * 1024 }

    /// Чи вже налаштовували автозапуск при першому старті.
    var didConfigureLaunchAtLogin: Bool {
        get { defaults.bool(forKey: Keys.didConfigureLaunchAtLogin) }
        set { defaults.set(newValue, forKey: Keys.didConfigureLaunchAtLogin) }
    }

    static let availableHistoryLimits = [10, 25, 50, 100, 200, 500, 1000]
    static let availableImageStorageLimitsMB = [100, 250, 500, 1000, 2000, 5000]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let data = defaults.data(forKey: Keys.hotKey),
           let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            hotKey = combo
        } else {
            hotKey = .defaultCombo
        }

        let storedLimit = defaults.integer(forKey: Keys.historyLimit)
        historyLimit = storedLimit > 0 ? storedLimit : 200

        positionNearCaret = defaults.bool(forKey: Keys.positionNearCaret)

        let storedStorage = defaults.integer(forKey: Keys.maxImageStorageMB)
        maxImageStorageMB = storedStorage > 0 ? storedStorage : 500

        if defaults.object(forKey: Keys.captureScreenshotFiles) == nil {
            captureScreenshotFiles = true
        } else {
            captureScreenshotFiles = defaults.bool(forKey: Keys.captureScreenshotFiles)
        }

        if defaults.object(forKey: Keys.copyScreenshotsToPasteboard) == nil {
            copyScreenshotsToPasteboard = true
        } else {
            copyScreenshotsToPasteboard = defaults.bool(forKey: Keys.copyScreenshotsToPasteboard)
        }
    }

    private func saveHotKey() {
        if let data = try? JSONEncoder().encode(hotKey) {
            defaults.set(data, forKey: Keys.hotKey)
        }
    }
}
