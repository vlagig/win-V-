import AppKit
import Combine
import SwiftUI

/// Вікно налаштувань (звичайне NSWindow з SwiftUI-вмістом).
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let settings: SettingsStore
    private let store: HistoryStore
    private var window: NSWindow?

    init(settings: SettingsStore, store: HistoryStore) {
        self.settings = settings
        self.store = store
        super.init()
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(settings: settings, store: store))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Налаштування — \(AppInfo.name)"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Звільняємо SwiftUI-вміст, щоб зупинити таймери та монітори записувача клавіш.
        window = nil
    }
}

/// Вікно-інструкція про надання прав Accessibility.
/// Закривається автоматично, щойно права надано.
final class AccessibilityWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var permissions: PermissionStatusModel?
    private var trustObservation: Any?

    var isShowing: Bool {
        window?.isVisible ?? false
    }

    func show() {
        if window == nil {
            let permissions = PermissionStatusModel()
            self.permissions = permissions
            permissions.startPolling()

            let view = AccessibilityPromptView(permissions: permissions) { [weak self] in
                self?.close()
            }
            let hosting = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: hosting)
            window.title = "Універсальний доступ — \(AppInfo.name)"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.delegate = self
            window.center()
            self.window = window

            trustObservation = permissions.$isTrusted
                .removeDuplicates()
                .sink { [weak self] trusted in
                    guard trusted else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        self?.close()
                    }
                }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        permissions?.stopPolling()
        permissions = nil
        trustObservation = nil
        window = nil
    }
}
