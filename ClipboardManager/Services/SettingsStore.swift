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

    /// Чи вже налаштовували автозапуск при першому старті.
    var didConfigureLaunchAtLogin: Bool {
        get { defaults.bool(forKey: Keys.didConfigureLaunchAtLogin) }
        set { defaults.set(newValue, forKey: Keys.didConfigureLaunchAtLogin) }
    }

    static let availableHistoryLimits = [50, 100, 200, 500, 1000]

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
    }

    private func saveHotKey() {
        if let data = try? JSONEncoder().encode(hotKey) {
            defaults.set(data, forKey: Keys.hotKey)
        }
    }
}
