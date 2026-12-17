import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Показує/ховає вікно історії, позиціонує його і обробляє клавіатуру.
final class PanelController: NSObject {
    static let panelSize = NSSize(width: 380, height: 520)
    private static let screenMargin: CGFloat = 8
    private static let cursorOffset: CGFloat = 10

    let viewModel: PanelViewModel
    private let settings: SettingsStore

    /// Застосунок, який був активним до показу вікна — у нього вставляємо.
    private(set) var previousApp: NSRunningApplication?

    private lazy var panel: ClipboardPanel = makePanel()
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    private var appActivationObserver: NSObjectProtocol?

    init(viewModel: PanelViewModel, settings: SettingsStore) {
        self.viewModel = viewModel
        self.settings = settings
        super.init()
    }

    var isVisible: Bool {
        panel.isVisible
    }

    // MARK: - Показ / приховування

    func toggle() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = frontmost
        }

        viewModel.prepareForShow()
        panel.setFrame(frameForPanel(), display: false)
        // Панель неактивуюча: стає key-вікном, але Telegram/браузер лишається активним.
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        installMonitors()
    }

    func hide() {
        removeMonitors()
        panel.orderOut(nil)
    }

    // MARK: - Створення панелі

    private func makePanel() -> ClipboardPanel {
        let size = Self.panelSize
        let panel = ClipboardPanel(contentRect: NSRect(origin: .zero, size: size))

        let container = ClipboardPanel.makeBlurContainer(size: size)
        let hostingView = NSHostingView(rootView: ClipboardHistoryView(viewModel: viewModel))
        hostingView.frame = container.bounds
        hostingView.autoresizingMask = [.width, .height]
        container.addSubview(hostingView)

        panel.contentView = container
        return panel
    }

    // MARK: - Позиціонування

    private func frameForPanel() -> NSRect {
        let size = Self.panelSize
        let anchorRect: NSRect
        if settings.positionNearCaret, let caret = CaretLocator.caretRect() {
            anchorRect = caret
        } else {
            let mouse = NSEvent.mouseLocation
            anchorRect = NSRect(x: mouse.x, y: mouse.y, width: 1, height: 1)
        }

        let anchorPoint = NSPoint(x: anchorRect.midX, y: anchorRect.midY)
        let screen = NSScreen.screens.first(where: { NSMouseInRect(anchorPoint, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else {
            return NSRect(origin: .zero, size: size)
        }

        let margin = Self.screenMargin
        let offset = Self.cursorOffset

        // За замовчуванням — нижче й праворуч від курсора.
        var origin = NSPoint(x: anchorRect.minX + offset, y: anchorRect.minY - size.height - offset)

        // Якщо внизу не вміщається — показуємо над курсором.
        if origin.y < visible.minY + margin {
            origin.y = anchorRect.maxY + offset
        }
        // Якщо праворуч не вміщається — показуємо ліворуч від курсора.
        if origin.x + size.width > visible.maxX - margin {
            origin.x = anchorRect.minX - size.width - offset
        }

        // Остаточне обмеження межами видимої області екрана.
        origin.x = min(max(origin.x, visible.minX + margin), visible.maxX - size.width - margin)
        origin.y = min(max(origin.y, visible.minY + margin), visible.maxY - size.height - margin)

        return NSRect(origin: origin, size: size)
    }

    // MARK: - Клавіатура та миша

    private func installMonitors() {
        removeMonitors()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            return self.handleKeyDown(event) ? nil : event
        }

        // Клік поза вікном (в іншому застосунку) — закрити.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.hide()
        }

        // Перемикання застосунку (⌘Tab тощо) — закрити.
        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier != Bundle.main.bundleIdentifier {
                self?.hide()
            }
        }
    }

    private func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
        if let appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivationObserver)
            self.appActivationObserver = nil
        }
    }

    private static let digitKeyCodes: [Int: Int] = [
        kVK_ANSI_1: 1, kVK_ANSI_2: 2, kVK_ANSI_3: 3, kVK_ANSI_4: 4, kVK_ANSI_5: 5,
        kVK_ANSI_6: 6, kVK_ANSI_7: 7, kVK_ANSI_8: 8, kVK_ANSI_9: 9,
        kVK_ANSI_Keypad1: 1, kVK_ANSI_Keypad2: 2, kVK_ANSI_Keypad3: 3,
        kVK_ANSI_Keypad4: 4, kVK_ANSI_Keypad5: 5, kVK_ANSI_Keypad6: 6,
        kVK_ANSI_Keypad7: 7, kVK_ANSI_Keypad8: 8, kVK_ANSI_Keypad9: 9
    ]

    /// Повертає true, якщо подію оброблено (і її не треба передавати далі).
    private func handleKeyDown(_ event: NSEvent) -> Bool {
        let keyCode = Int(event.keyCode)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasCommand = flags.contains(.command)
        let hasOtherModifiers = flags.contains(.option) || flags.contains(.control)

        switch keyCode {
        case kVK_Escape:
            hide()
            return true

        case kVK_DownArrow:
            viewModel.moveSelection(by: 1)
            return true

        case kVK_UpArrow:
            viewModel.moveSelection(by: -1)
            return true

        case kVK_PageDown:
            viewModel.moveSelection(by: 4)
            return true

        case kVK_PageUp:
            viewModel.moveSelection(by: -4)
            return true

        case kVK_Return, kVK_ANSI_KeypadEnter:
            viewModel.pasteSelected()
            return true

        case kVK_ANSI_P where hasCommand:
            // ⌘P — закріпити / відкріпити вибрану картку.
            viewModel.togglePinSelected()
            return true

        case kVK_Delete, kVK_ForwardDelete:
            viewModel.deleteSelected()
            return true

        default:
            break
        }

        if !hasCommand && !hasOtherModifiers, let position = Self.digitKeyCodes[keyCode] {
            viewModel.paste(atPosition: position)
            return true
        }

        // ⌘W всередині панелі — просто закрити вікно.
        if hasCommand && (keyCode == kVK_ANSI_W) {
            hide()
            return true
        }

        return false
    }
}
