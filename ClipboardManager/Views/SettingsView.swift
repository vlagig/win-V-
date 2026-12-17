import SwiftUI

/// Вікно налаштувань: гаряча клавіша, автозапуск, розмір історії, дозволи.
struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var store: HistoryStore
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

                Toggle("Відкривати біля текстового курсора (якщо застосунок це підтримує)", isOn: $settings.positionNearCaret)
            }

            Section("Розмір буфера") {
                Picker("Максимум записів в історії", selection: $settings.historyLimit) {
                    ForEach(SettingsStore.availableHistoryLimits, id: \.self) { value in
                        Text(String(value)).tag(value)
                    }
                }
                Picker("Місце під зображення", selection: $settings.maxImageStorageMB) {
                    ForEach(SettingsStore.availableImageStorageLimitsMB, id: \.self) { value in
                        Text(Self.formatMegabytes(value)).tag(value)
                    }
                }
                HStack {
                    Text("Зараз у буфері")
                    Spacer()
                    Text("\(store.items.count) записів · зображення \(Self.formatBytes(store.imageStorageBytes))")
                        .foregroundColor(.secondary)
                }
                Text("Закріплені елементи не враховуються в ліміті записів і ніколи не видаляються автоматично. Коли ліміт перевищено, зникають найстаріші записи.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Скріншоти та фото") {
                Toggle("Автоматично додавати нові скріншоти (⇧⌘3, ⇧⌘4, ⇧⌘5)", isOn: $settings.captureScreenshotFiles)
                Toggle("Одразу копіювати новий скріншот у буфер (⌘V вставить його)", isOn: $settings.copyScreenshotsToPasteboard)
                    .disabled(!settings.captureScreenshotFiles)
                Text("Скріншоти в буфер (⌃⇧⌘4), скопійовані фото з Фото, браузера, Telegram і файли-зображення з Finder (⌘C) зберігаються завжди.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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

    static func formatMegabytes(_ megabytes: Int) -> String {
        megabytes >= 1000 ? "\(megabytes / 1000) ГБ" : "\(megabytes) МБ"
    }

    static func formatBytes(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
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
