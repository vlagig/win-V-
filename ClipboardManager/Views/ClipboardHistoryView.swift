import SwiftUI

/// Головний вміст вікна історії (380 × 520).
struct ClipboardHistoryView: View {
    @ObservedObject var viewModel: PanelViewModel

    var body: some View {
        VStack(spacing: 0) {
            header
            content
            footer
        }
        .frame(width: PanelController.panelSize.width, height: PanelController.panelSize.height)
        .overlay(
            // Тонка внутрішня обводка вікна.
            RoundedRectangle(cornerRadius: ClipboardPanel.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }

    // MARK: - Верхня панель

    private var header: some View {
        HStack(alignment: .center) {
            Text("Буфер обміну")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.primary)

            Spacer()

            Button("Очистити все") {
                viewModel.clearAll()
            }
            .buttonStyle(CompactCapsuleButtonStyle())
            .disabled(!viewModel.hasUnpinnedItems)
            .help("Видалити всі незакріплені елементи")

            Button {
                viewModel.openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Налаштування (розмір буфера, гаряча клавіша…)")
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    // MARK: - Список

    @ViewBuilder
    private var content: some View {
        if viewModel.items.isEmpty {
            EmptyHistoryView(hotKey: viewModel.hotKeyDisplay)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(viewModel.items.enumerated()), id: \.element.id) { index, item in
                            ClipboardCardView(
                                item: item,
                                position: index + 1,
                                isSelected: item.id == viewModel.selectedID,
                                store: viewModel.store,
                                onPaste: { viewModel.paste(item) },
                                onTogglePin: { viewModel.togglePin(item) },
                                onDelete: { viewModel.delete(item) }
                            )
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                    .padding(.bottom, 12)
                }
                .onChange(of: viewModel.selectedID) { newID in
                    guard let newID else { return }
                    withAnimation(.easeInOut(duration: 0.15)) {
                        proxy.scrollTo(newID)
                    }
                }
                .onChange(of: viewModel.showToken) { _ in
                    if let first = viewModel.items.first?.id {
                        proxy.scrollTo(first, anchor: .top)
                    }
                }
            }
        }
    }

    // MARK: - Футер

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)
            Text("↑↓ Вибір  ·  ↵ Вставити  ·  1–9 Швидко  ·  esc Закрити")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Color.primary.opacity(0.03))
        }
    }
}

// MARK: - Порожній стан

private struct EmptyHistoryView: View {
    let hotKey: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 34, weight: .light))
                .foregroundColor(.secondary)
            Text("Тут з'являтиметься все, що ви копіюєте")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.primary)
            Text("Скопіюйте текст або зображення (⌘C),\nа потім натисніть \(hotKey), щоб вставити його.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}

// MARK: - Стиль кнопки «Очистити все»

struct CompactCapsuleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.primary.opacity(isEnabled ? 1 : 0.4))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.22 : 0.12))
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
