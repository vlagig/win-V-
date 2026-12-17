import Foundation

/// Стежить за новими скріншотами, які macOS зберігає у файл (⇧⌘3, ⇧⌘4, ⇧⌘5 —
/// за замовчуванням на Робочий стіл), і додає їх в історію буфера, як у Windows (Win+Shift+S).
/// Працює через Spotlight (`kMDItemIsScreenCapture`), тому не залежить від папки збереження.
final class ScreenshotWatcher {
    private let monitor: ClipboardMonitor
    /// Чи класти новий скріншот ще й у системний буфер обміну (щоб ⌘V одразу його вставляв).
    var copyToPasteboard = true
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var startDate = Date()
    private var processedPaths = Set<String>()

    init(monitor: ClipboardMonitor) {
        self.monitor = monitor
    }

    var isRunning: Bool { query != nil }

    func start() {
        guard query == nil else { return }
        startDate = Date()

        let query = NSMetadataQuery()
        query.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1")
        query.searchScopes = [NSMetadataQueryLocalComputerScope]
        query.notificationBatchingInterval = 0.3

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) { [weak self] _ in
            // Початкові результати — це старі скріншоти; лише запам'ятовуємо їх.
            self?.rememberExistingResults()
        })
        observers.append(center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) { [weak self] notification in
            self?.handleUpdate(notification)
        })

        self.query = query
        query.start()
        requestFolderAccess()
    }

    /// Папка, куди macOS зберігає скріншоти (за замовчуванням — Робочий стіл).
    static var screenshotFolder: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
           !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return home.appendingPathComponent("Desktop", isDirectory: true)
    }

    /// Звертаємося до папки скріншотів одразу при запуску: якщо доступу ще немає,
    /// macOS покаже запит «… хоче отримати доступ до файлів у папці Робочий стіл» зараз,
    /// а не в момент першого скріншота (коли його легко пропустити).
    private func requestFolderAccess() {
        let folder = Self.screenshotFolder
        DispatchQueue.global(qos: .utility).async {
            _ = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
        }
    }

    func stop() {
        query?.stop()
        query = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }

    private func rememberExistingResults() {
        guard let query else { return }
        query.disableUpdates()
        for case let item as NSMetadataItem in query.results {
            if let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                processedPaths.insert(path)
            }
        }
        query.enableUpdates()
    }

    private func handleUpdate(_ notification: Notification) {
        var items: [NSMetadataItem] = []
        if let added = notification.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] {
            items += added
        }
        if let changed = notification.userInfo?[NSMetadataQueryUpdateChangedItemsKey] as? [NSMetadataItem] {
            items += changed
        }

        for item in items {
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  !processedPaths.contains(path) else { continue }

            let url = URL(fileURLWithPath: path)
            // Лише нові файли-зображення (запис екрана .mov теж має цю позначку).
            guard ImageProcessor.isImageFile(url) else { continue }
            let created = (item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date) ?? Date()
            guard created >= startDate.addingTimeInterval(-2) else {
                processedPaths.insert(path)
                continue
            }
            // Прихований тимчасовий файл, який screencapture ще перейменує.
            guard !url.lastPathComponent.hasPrefix(".") else { continue }

            processedPaths.insert(path)
            monitor.addImageFile(at: url, sourceApp: "com.apple.screencaptureui", copyToPasteboard: copyToPasteboard)
        }
    }
}
