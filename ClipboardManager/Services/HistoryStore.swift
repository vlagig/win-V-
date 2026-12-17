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

    /// Ліміт місця на диску під зображення (у байтах). Найстаріші незакріплені
    /// зображення видаляються, коли його перевищено.
    var maxImageStorageBytes: Int {
        didSet { trimIfNeeded() }
    }

    /// Скільки місця зараз займають зображення історії.
    @Published private(set) var imageStorageBytes: Int = 0

    private let fileManager = FileManager.default
    private let baseURL: URL
    private let historyURL: URL
    let imagesURL: URL

    private let ioQueue = DispatchQueue(label: "clipboard.history.io", qos: .utility)
    private let thumbnailQueue = DispatchQueue(label: "clipboard.history.thumbnails", qos: .userInitiated, attributes: .concurrent)
    private var pendingSave: DispatchWorkItem?
    private let thumbnailCache = NSCache<NSString, NSImage>()

    init(maxUnpinnedItems: Int, maxImageStorageBytes: Int) {
        self.maxUnpinnedItems = maxUnpinnedItems
        self.maxImageStorageBytes = maxImageStorageBytes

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
    func addImage(fileName: String, pixelSize: CGSize, byteCount: Int, hash: String, sourceApp: String?) {
        if bumpExisting(hash: hash) {
            try? fileManager.removeItem(at: imagesURL.appendingPathComponent(fileName))
            return
        }
        insert(.makeImage(fileName: fileName, pixelSize: pixelSize, byteCount: byteCount, hash: hash, sourceApp: sourceApp))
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
        recalculateImageStorage()
        scheduleSave()
    }

    /// «Очистити все»: видаляє лише незакріплені елементи.
    func clearUnpinned() {
        let removed = items.filter { !$0.isPinned }
        guard !removed.isEmpty else { return }
        items.removeAll { !$0.isPinned }
        removeFiles(for: removed)
        recalculateImageStorage()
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
        var removed: [ClipboardItem] = []

        // 1. Ліміт кількості записів. items відсортовані від найновіших, тому зайві — в кінці.
        let unpinned = items.filter { !$0.isPinned }
        if unpinned.count > maxUnpinnedItems {
            removed += unpinned.suffix(unpinned.count - maxUnpinnedItems)
        }

        // 2. Ліміт місця під зображення: видаляємо найстаріші незакріплені картинки.
        let removedIDs = Set(removed.map(\.id))
        var total = items
            .filter { !removedIDs.contains($0.id) }
            .reduce(0) { $0 + ($1.imageByteCount ?? 0) }
        if total > maxImageStorageBytes {
            let oldestImagesFirst = items
                .filter { $0.kind == .image && !$0.isPinned && !removedIDs.contains($0.id) }
                .reversed()
            for item in oldestImagesFirst where total > maxImageStorageBytes {
                removed.append(item)
                total -= item.imageByteCount ?? 0
            }
        }

        if !removed.isEmpty {
            let ids = Set(removed.map(\.id))
            items.removeAll { ids.contains($0.id) }
            removeFiles(for: removed)
            scheduleSave()
        }
        recalculateImageStorage()
    }

    private func recalculateImageStorage() {
        let total = items.reduce(0) { $0 + ($1.imageByteCount ?? 0) }
        if total != imageStorageBytes {
            imageStorageBytes = total
        }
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

        // Пропускаємо зображення, файли яких зникли; дописуємо розмір файлів зі старих версій.
        var valid: [ClipboardItem] = []
        for var item in decoded {
            if item.kind == .image {
                guard let url = imageURL(for: item), fileManager.fileExists(atPath: url.path) else { continue }
                if item.imageByteCount == nil {
                    item.imageByteCount = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                }
            }
            valid.append(item)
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
