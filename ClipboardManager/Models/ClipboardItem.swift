import Foundation

/// Тип вмісту елемента історії.
enum ClipboardItemKind: String, Codable {
    case text
    case image
}

/// Один запис історії буфера обміну.
/// Текст зберігається прямо в JSON, зображення — окремим PNG-файлом у папці `Images`.
struct ClipboardItem: Identifiable, Codable, Equatable {
    let id: UUID
    let kind: ClipboardItemKind
    var text: String?
    var imageFileName: String?
    var imageWidth: Double?
    var imageHeight: Double?
    /// Розмір PNG-файлу на диску (для ліміту місця під зображення).
    var imageByteCount: Int?
    let contentHash: String
    let createdAt: Date
    var lastCopiedAt: Date
    var isPinned: Bool
    var pinnedAt: Date?
    var sourceAppBundleID: String?

    static func makeText(_ text: String, hash: String, sourceApp: String?) -> ClipboardItem {
        let now = Date()
        return ClipboardItem(
            id: UUID(),
            kind: .text,
            text: text,
            imageFileName: nil,
            imageWidth: nil,
            imageHeight: nil,
            imageByteCount: nil,
            contentHash: hash,
            createdAt: now,
            lastCopiedAt: now,
            isPinned: false,
            pinnedAt: nil,
            sourceAppBundleID: sourceApp
        )
    }

    static func makeImage(fileName: String, pixelSize: CGSize, byteCount: Int, hash: String, sourceApp: String?) -> ClipboardItem {
        let now = Date()
        return ClipboardItem(
            id: UUID(),
            kind: .image,
            text: nil,
            imageFileName: fileName,
            imageWidth: Double(pixelSize.width),
            imageHeight: Double(pixelSize.height),
            imageByteCount: byteCount,
            contentHash: hash,
            createdAt: now,
            lastCopiedAt: now,
            isPinned: false,
            pinnedAt: nil,
            sourceAppBundleID: sourceApp
        )
    }

    /// Текст для показу в картці: без зайвих пробілів по краях і обмеженої довжини,
    /// щоб SwiftUI не верстав мегабайти тексту.
    var displayText: String {
        guard let text else { return "" }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = trimmed.count > 600 ? String(trimmed.prefix(600)) + "…" : trimmed
        return limited.replacingOccurrences(of: "\t", with: "    ")
    }

    /// Чи є текст посиланням (для підказки/іконки).
    var isLink: Bool {
        guard kind == .text, let text else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: { $0.isWhitespace }) else { return false }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https", "ftp", "mailto", "tg"].contains(scheme)
    }
}
