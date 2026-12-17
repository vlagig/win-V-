import SwiftUI

/// Точка входу. Застосунок живе в рядку меню (LSUIElement = YES в Info.plist),
/// тому жодних звичайних вікон тут немає — усім керує AppDelegate.
@main
struct ClipboardManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Порожня сцена: вікно налаштувань відкривається власним контролером з меню іконки.
        Settings {
            EmptyView()
        }
    }
}
