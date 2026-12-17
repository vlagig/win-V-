import AppKit
import Carbon.HIToolbox

/// Вставка вибраного елемента в активне поле введення:
/// 1) записати елемент у NSPasteboard (без дубліката в історії),
/// 2) повернути фокус попередньому застосунку,
/// 3) емулювати ⌘V через CGEvent — текст/картинка вставляється в позицію курсора.
final class PasteService {
    private let monitor: ClipboardMonitor
    private let store: HistoryStore

    /// Викликається, якщо немає прав Accessibility (показати вікно з інструкцією).
    var onAccessibilityMissing: (() -> Void)?

    init(monitor: ClipboardMonitor, store: HistoryStore) {
        self.monitor = monitor
        self.store = store
    }

    /// Вставляє елемент у застосунок `targetApp` (той, що був активним до показу вікна).
    func paste(_ item: ClipboardItem, into targetApp: NSRunningApplication?) {
        guard copyToPasteboard(item) else {
            NSSound.beep()
            return
        }

        // Без прав Accessibility емуляція ⌘V не спрацює. Елемент уже в буфері —
        // користувач може вставити його вручну, а ми показуємо інструкцію.
        guard AccessibilityService.isTrusted else {
            onAccessibilityMissing?()
            return
        }

        let ownBundleID = Bundle.main.bundleIdentifier
        guard let app = targetApp, app.bundleIdentifier != ownBundleID, !app.isTerminated else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                PasteService.postCommandV()
            }
            return
        }

        if !app.isActive {
            app.activate(options: [])
        }
        waitUntilActive(app, attemptsLeft: 15) {
            PasteService.postCommandV()
        }
    }

    /// Лише копіює елемент у системний буфер (без вставки).
    @discardableResult
    func copyToPasteboard(_ item: ClipboardItem) -> Bool {
        let pasteboard = NSPasteboard.general
        var success = false

        switch item.kind {
        case .text:
            guard let text = item.text else { return false }
            monitor.performWithoutRecording {
                pasteboard.clearContents()
                success = pasteboard.setString(text, forType: .string)
            }

        case .image:
            guard let pngData = store.imageData(for: item) else { return false }
            let tiffData = NSBitmapImageRep(data: pngData)?.tiffRepresentation
            monitor.performWithoutRecording {
                pasteboard.clearContents()
                var types: [NSPasteboard.PasteboardType] = [.png]
                if tiffData != nil { types.append(.tiff) }
                pasteboard.declareTypes(types, owner: nil)
                success = pasteboard.setData(pngData, forType: .png)
                if let tiffData {
                    success = pasteboard.setData(tiffData, forType: .tiff) || success
                }
            }
        }
        return success
    }

    /// Чекає (до ~300 мс), поки цільовий застосунок стане активним, і тоді вставляє.
    /// Мінімальна затримка ~40 мс потрібна, щоб вікно встигло отримати фокус клавіатури.
    private func waitUntilActive(_ app: NSRunningApplication, attemptsLeft: Int, then action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            if app.isActive || attemptsLeft <= 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: action)
            } else {
                self?.waitUntilActive(app, attemptsLeft: attemptsLeft - 1, then: action)
            }
        }
    }

    /// Емуляція системного натискання ⌘V.
    static func postCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        // Не даємо фізично затиснутим клавішам (наприклад ⌥ від гарячої клавіші) змішатися з подією.
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )

        let vKey = CGKeyCode(kVK_ANSI_V)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
