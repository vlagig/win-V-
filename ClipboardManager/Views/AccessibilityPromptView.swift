import SwiftUI

/// Вікно-інструкція: як надати права «Універсальний доступ».
struct AccessibilityPromptView: View {
    @ObservedObject var permissions: PermissionStatusModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: permissions.isTrusted ? "checkmark.shield.fill" : "hand.raised.fill")
                    .font(.system(size: 30))
                    .foregroundColor(permissions.isTrusted ? .green : .accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text(permissions.isTrusted ? "Доступ надано" : "Потрібен «Універсальний доступ»")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Без нього застосунок не зможе вставляти вибраний текст чи зображення прямо в поле введення (емуляція ⌘V).")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                step(1, "Натисніть «Відкрити Системні налаштування».")
                step(2, "Перейдіть: Конфіденційність і безпека → Універсальний доступ.")
                step(3, "Увімкніть перемикач навпроти «VLAGIG CLIPBOARD» (за потреби натисніть «+» і додайте застосунок).")
                step(4, "Поверніться сюди — вікно закриється автоматично, щойно доступ буде надано.")
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )

            HStack {
                Button("Пізніше", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Відкрити Системні налаштування") {
                    AccessibilityService.requestAccess()
                    AccessibilityService.openAccessibilitySettings()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(permissions.isTrusted)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number).")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 16, alignment: .trailing)
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
