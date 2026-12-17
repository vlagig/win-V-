import AppKit
import Combine
import CryptoKit
import ImageIO

/// Сховище історії: список елементів у пам'яті + збереження в
/// ~/Library/Application Support/<bundle id>/history.json та папку Images/.
final class HistoryStore: ObservableObject {
    /// Елементи вже відсортовані для показу: спочатку закріплені, далі — найсвіжіші.
    @Published private(set) var items: [ClipboardItem] = []

    var maxUnpinnedItems: Int {
        didSet { trimIfNeeded() }
    }

    private let fileManager = FileManager.default
    private let baseURL: URL
    private let historyURL: URL
    let imagesURL: URL

    private let ioQueue = DispatchQueue(label: "clipboard.history.io", qos: .utility)
    private let thumbnailQueue = DispatchQueue(label: "clipboard.history.thumbnails", qos: .userInitiated, attributes: .concurrent)
    private var pendingSave: DispatchWorkItem?
    private let thumbnailCache = NSCache<NSString, NSImage>()

    init(maxUnpinnedItems: Int) {
        self.maxUnpinnedItems = maxUnpinnedItems

        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let folderName = Bundle.main.bundleIdentifier ?? "ClipboardManager"
        baseURL = appSupport.appendingPathComponent(folderName, isDirectory: true)
        historyURL = baseURL.appendingPathComponent("history.json")
        imagesURL = baseURL.appendingPathComponent("Images", isDirectory: true)

        try? fileManager.createDirectory(at: imagesURL, withIntermediateDirectories: true)
        thumbnailCache.countLimit = 150
        load()
    }

    // MARK: - Хешування

    static func hash(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Додавання

    func addText(_ text: String, sourceApp: String?) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let hash = Self.hash(of: Data(text.utf8))
        if bumpExisting(hash: hash) { return }
        insert(.makeText(text, hash: hash, sourceApp: sourceApp))
    }

    /// Чи є вже елемент з таким хешем (для дедуплікації зображень до запису файлу).
    func containsItem(withHash hash: String) -> Bool {
        items.contains { $0.contentHash == hash }
    }

    /// Піднімає вже наявний елемент нагору (дедуплікація). Повертає true, якщо елемент знайдено.
    @discardableResult
    func bumpExisting(hash: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.contentHash == hash }) else { return false }
        items[index].lastCopiedAt = Date()
        resort()
        scheduleSave()
        return true
    }

    /// Додає зображення, PNG-файл якого вже записано в `imagesURL`.
    func addImage(fileName: String, pixelSize: CGSize, hash: String, sourceApp: String?) {
        if bumpExisting(hash: hash) {
            try? fileManager.removeItem(at: imagesURL.appendingPathComponent(fileName))
            return
        }
        insert(.makeImage(fileName: fileName, pixelSize: pixelSize, hash: hash, sourceApp: sourceApp))
    }

    private func insert(_ item: ClipboardItem) {
        items.append(item)
        resort()
        trimIfNeeded()
        scheduleSave()
    }

    // MARK: - Дії з елементами

    func togglePin(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isPinned.toggle()
        items[index].pinnedAt = items[index].isPinned ? Date() : nil
        if !items[index].isPinned {
            // Відкріплений елемент повертається на верх звичайного списку.
            items[index].lastCopiedAt = Date()
        }
        resort()
        trimIfNeeded()
        scheduleSave()
    }

    func delete(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: index)
        removeFiles(for: [removed])
        scheduleSave()
    }

    /// «Очистити все»: видаляє лише незакріплені елементи.
    func clearUnpinned() {
        let removed = items.filter { !$0.isPinned }
        guard !removed.isEmpty else { return }
        items.removeAll { !$0.isPinned }
        removeFiles(for: removed)
        scheduleSave()
    }

    var hasUnpinnedItems: Bool {
        items.contains { !$0.isPinned }
    }

    // MARK: - Зображення

    func imageURL(for item: ClipboardItem) -> URL? {
        guard item.kind == .image, let name = item.imageFileName else { return nil }
        return imagesURL.appendingPathComponent(name)
    }

    func imageData(for item: ClipboardItem) -> Data? {
        guard let url = imageURL(for: item) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Зменшене прев'ю для картки (кешується, генерується у фоні через ImageIO).
    func thumbnail(for item: ClipboardItem, maxPixelSize: CGFloat = 640) async -> NSImage? {
        guard let url = imageURL(for: item) else { return nil }
        let key = url.lastPathComponent as NSString
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }
        let queue = thumbnailQueue
        let image: NSImage? = await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: HistoryStore.makeThumbnail(url: url, maxPixelSize: maxPixelSize))
            }
        }
        if let image {
            thumbnailCache.setObject(image, forKey: key)
        }
        return image
    }

    private static func makeThumbnail(url: URL, maxPixelSize: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    // MARK: - Сортування та обмеження

    private func resort() {
        items.sort(by: HistoryStore.displayOrder)
    }

    private static func displayOrder(_ lhs: ClipboardItem, _ rhs: ClipboardItem) -> Bool {
        if lhs.isPinned != rhs.isPinned {
            return lhs.isPinned
        }
        if lhs.isPinned {
            return (lhs.pinnedAt ?? lhs.lastCopiedAt) > (rhs.pinnedAt ?? rhs.lastCopiedAt)
        }
        return lhs.lastCopiedAt > rhs.lastCopiedAt
    }

    private func trimIfNeeded() {
        let unpinned = items.filter { !$0.isPinned }
        guard unpinned.count > maxUnpinnedItems else { return }
        // items відсортовані від найновіших, тому зайві — в кінці.
        let overflow = Array(unpinned.suffix(unpinned.count - maxUnpinnedItems))
        let overflowIDs = Set(overflow.map(\.id))
        items.removeAll { overflowIDs.contains($0.id) }
        removeFiles(for: overflow)
        scheduleSave()
    }

    private func removeFiles(for removedItems: [ClipboardItem]) {
        let urls = removedItems.compactMap { imageURL(for: $0) }
        guard !urls.isEmpty else { return }
        for url in urls {
            thumbnailCache.removeObject(forKey: url.lastPathComponent as NSString)
        }
        ioQueue.async {
            let fm = FileManager.default
            for url in urls {
                try? fm.removeItem(at: url)
            }
        }
    }

    // MARK: - Збереження

    private func scheduleSave() {
        pendingSave?.cancel()
        let snapshot = items
        let url = historyURL
        let work = DispatchWorkItem {
            HistoryStore.write(snapshot, to: url)
        }
        pendingSave = work
        ioQueue.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Синхронне збереження (викликається при завершенні застосунку).
    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        let snapshot = items
        let url = historyURL
        ioQueue.sync {
            HistoryStore.write(snapshot, to: url)
        }
    }

    private static func write(_ items: [ClipboardItem], to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    private func load() {
        guard let data = try? Data(contentsOf: historyURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([ClipboardItem].self, from: data) else { return }

        // Пропускаємо зображення, файли яких зникли.
        let valid = decoded.filter { item in
            guard item.kind == .image else { return true }
            guard let url = imageURL(for: item) else { return false }
            return fileManager.fileExists(atPath: url.path)
        }
        items = valid.sorted(by: HistoryStore.displayOrder)
        cleanUpOrphanImages()
        trimIfNeeded()
    }

    /// Видаляє файли зображень, на які більше не посилається жоден запис.
    private func cleanUpOrphanImages() {
        // Виконується синхронно під час запуску, ще до старту монітора,
        // щоб не зачепити щойно записані нові зображення.
        let referenced = Set(items.compactMap(\.imageFileName))
        guard let files = try? fileManager.contentsOfDirectory(atPath: imagesURL.path) else { return }
        for file in files where !referenced.contains(file) {
            try? fileManager.removeItem(at: imagesURL.appendingPathComponent(file))
        }
    }
}
