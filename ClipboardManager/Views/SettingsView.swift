import SwiftUI

/// Вікно налаштувань: гаряча клавіша, автозапуск, розмір історії, дозволи.
struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @StateObject private var permissions = PermissionStatusModel()

    @State private var launchAtLogin = LaunchAtLoginService.isEnabled
    @State private var launchError: String?

    var body: some View {
        Form {
            Section("Гаряча клавіша") {
                HStack(alignment: .top) {
                    Text("Показати історію буфера")
                    Spacer()
                    HotKeyRecorderView(combo: $settings.hotKey)
                }
                if settings.hotKey != .defaultCombo {
                    Button("Скинути до ⌥V") {
                        settings.hotKey = .defaultCombo
                    }
                }
            }

            Section("Загальні") {
                Toggle("Запускати при вході в систему", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if let launchError {
                    Text(launchError)
                        .font(.system(size: 11))
                        .foregroundColor(.red)
                }
                if LaunchAtLoginService.requiresApproval {
                    HStack {
                        Text("Потрібне підтвердження в «Об'єктах входу»")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Відкрити") { LaunchAtLoginService.openLoginItemsSettings() }
                    }
                }

                Picker("Кількість записів в історії", selection: $settings.historyLimit) {
                    ForEach(SettingsStore.availableHistoryLimits, id: \.self) { value in
                        Text(String(value)).tag(value)
                    }
                }

                Toggle("Відкривати біля текстового курсора (якщо застосунок це підтримує)", isOn: $settings.positionNearCaret)
            }

            Section("Дозволи") {
                HStack {
                    Image(systemName: permissions.isTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(permissions.isTrusted ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Універсальний доступ")
                        Text(permissions.isTrusted
                             ? "Надано — вставка в активне поле працює."
                             : "Не надано — без нього елемент лише копіюється, без автовставки.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if !permissions.isTrusted {
                        Button("Надати доступ") {
                            AccessibilityService.requestAccess()
                            AccessibilityService.openAccessibilitySettings()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            launchAtLogin = LaunchAtLoginService.isEnabled
            permissions.startPolling()
        }
        .onDisappear {
            permissions.stopPolling()
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLoginService.setEnabled(enabled)
            launchError = nil
        } catch {
            launchError = "Не вдалося змінити автозапуск: \(error.localizedDescription)"
        }
        launchAtLogin = LaunchAtLoginService.isEnabled || LaunchAtLoginService.requiresApproval
    }
}

/// Періодично перевіряє, чи надано права Accessibility (щоб UI оновився одразу після надання).
final class PermissionStatusModel: ObservableObject {
    @Published private(set) var isTrusted = AccessibilityService.isTrusted
    private var timer: Timer?

    func startPolling() {
        stopPolling()
        isTrusted = AccessibilityService.isTrusted
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let trusted = AccessibilityService.isTrusted
            if trusted != self.isTrusted {
                self.isTrusted = trusted
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    deinit {
        timer?.invalidate()
    }
}
