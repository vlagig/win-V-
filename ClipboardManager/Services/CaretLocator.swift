import AppKit
import ApplicationServices

/// Визначає позицію текстового курсора (каретки) в активному застосунку через Accessibility API.
/// Працює в нативних полях (Telegram для macOS, Safari, Notes, Pages…);
/// деякі застосунки (частина Electron/Qt) цієї інформації не надають — тоді повертається nil.
enum CaretLocator {
    /// Прямокутник каретки в координатах AppKit (початок — лівий нижній кут головного екрана).
    static func caretRect() -> NSRect? {
        guard AccessibilityService.isTrusted else { return nil }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedValue) == .success,
              let focusedValue,
              CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else {
            return nil
        }
        let element = focusedValue as! AXUIElement

        var rangeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeValue) == .success,
              let rangeValue else {
            return nil
        }

        var boundsValue: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsValue
        ) == .success,
              let boundsValue,
              CFGetTypeID(boundsValue) == AXValueGetTypeID() else {
            return nil
        }

        var rect = CGRect.zero
        guard AXValueGetValue(boundsValue as! AXValue, .cgRect, &rect) else { return nil }
        guard rect.origin != .zero, rect.height > 0 else { return nil }

        // AX використовує координати з початком у лівому верхньому куті головного екрана.
        guard let primaryScreen = NSScreen.screens.first else { return nil }
        let flippedY = primaryScreen.frame.maxY - rect.maxY
        return NSRect(x: rect.minX, y: flippedY, width: max(rect.width, 1), height: rect.height)
    }
}
