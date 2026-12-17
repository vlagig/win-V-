import AppKit
import ApplicationServices

/// Перевірка та запит прав «Універсальний доступ» (Accessibility).
/// Вони потрібні, щоб емулювати ⌘V через CGEvent і читати позицію текстового курсора.
enum AccessibilityService {
    /// Чи надано права (без показу системного діалогу).
    static var isTrusted: Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Перевіряє права і, якщо їх немає, показує системний запит
    /// (заодно додає застосунок у список «Універсальний доступ»).
    @discardableResult
    static func requestAccess() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Відкриває «Системні налаштування → Конфіденційність і безпека → Універсальний доступ».
    static func openAccessibilitySettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
