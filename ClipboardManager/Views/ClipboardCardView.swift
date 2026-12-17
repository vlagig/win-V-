import SwiftUI

/// Картка одного елемента історії (текст або зображення).
struct ClipboardCardView: View {
    let item: ClipboardItem
    /// Порядковий номер (1, 2, 3…) — для швидкої вставки цифрами.
    let position: Int
    let isSelected: Bool
    let store: HistoryStore
    let onPaste: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private let cornerRadius: CGFloat = 10

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            contentView
                .frame(maxWidth: .infinity, alignment: .topLeading)

            controls
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .frame(minHeight: 96, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.primary.opacity(backgroundOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.primary.opacity(0.85) : Color.primary.opacity(0.06),
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture(perform: onPaste)
        .help(position <= 9 ? "Натисніть \(position), щоб вставити" : "")
        .animation(.easeOut(duration: 0.12), value: isSelected)
    }

    private var backgroundOpacity: Double {
        if isSelected { return 0.11 }
        if isHovered { return 0.08 }
        return 0.05
    }

    // MARK: - Вміст

    @ViewBuilder
    private var contentView: some View {
        switch item.kind {
        case .text:
            Text(item.displayText)
                .font(.system(size: 16))
                .foregroundColor(.primary)
                .lineLimit(3)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)

        case .image:
            ImageThumbnailView(item: item, store: store)
        }
    }

    // MARK: - Кнопки праворуч

    private var controls: some View {
        VStack(spacing: 0) {
            Menu {
                Button("Вставити", action: onPaste)
                Button(item.isPinned ? "Відкріпити" : "Закріпити", action: onTogglePin)
                Divider()
                Button("Видалити", action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 28, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Дії")

            Spacer(minLength: 8)

            Button(action: onTogglePin) {
                Image(systemName: item.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 13, weight: .medium))
                    .rotationEffect(.degrees(45))
                    .foregroundColor(item.isPinned ? .accentColor : .secondary)
                    .frame(width: 28, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.isPinned ? "Відкріпити (⌘P)" : "Закріпити (⌘P)")
        }
        .frame(width: 28)
        .frame(minHeight: 76)
    }
}

// MARK: - Прев'ю зображення

private struct ImageThumbnailView: View {
    let item: ClipboardItem
    let store: HistoryStore

    @State private var image: NSImage?

    private let maxSize = CGSize(width: 210, height: 110)

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: maxSize.width, maxHeight: maxSize.height, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                    )
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .frame(width: 160, height: 90)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 20))
                            .foregroundColor(.secondary)
                    )
            }
        }
        .task(id: item.id) {
            image = await store.thumbnail(for: item)
        }
    }
}
