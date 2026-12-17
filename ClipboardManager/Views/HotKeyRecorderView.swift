import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Поле запису нової гарячої клавіші: натисніть і введіть комбінацію (Esc — скасувати).
struct HotKeyRecorderView: View {
    @Binding var combo: HotKeyCombo

    @State private var isRecording = false
    @State private var monitor: Any?
    @State private var hint: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button(action: toggleRecording) {
                Text(isRecording ? "Натисніть комбінацію…" : combo.displayString)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .frame(minWidth: 150)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isRecording ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            if let hint {
                Text(hint)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        }
        .onDisappear(perform: stopRecording)
    }

    private func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        // Тимчасово знімаємо поточну гарячу клавішу, щоб її можна було «перезаписати».
        HotKeyManager.shared.unregister()
        isRecording = true
        hint = "Використовуйте ⌘, ⌥ або ⌃ + клавіша. Esc — скасувати."

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape {
                stopRecording()
                return nil
            }
            if let newCombo = HotKeyCombo(event: event) {
                combo = newCombo
                stopRecording()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if isRecording {
            isRecording = false
            hint = nil
            // Відновлюємо реєстрацію (нову, якщо комбінацію змінено; стару — якщо скасовано).
            HotKeyManager.shared.register(combo)
        }
    }
}
