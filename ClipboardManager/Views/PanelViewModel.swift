import AppKit
import Combine

/// Стан вікна історії: список, вибраний елемент, дії.
final class PanelViewModel: ObservableObject {
    let store: HistoryStore
    let settings: SettingsStore

    @Published var selectedID: UUID?
    /// Змінюється при кожному показі вікна — список прокручується на початок.
    @Published private(set) var showToken = UUID()

    /// Вставити елемент у попередній застосунок (налаштовує AppDelegate).
    var onPaste: ((ClipboardItem) -> Void)?

    /// Відкрити вікно налаштувань (налаштовує AppDelegate).
    var onOpenSettings: (() -> Void)?

    func openSettings() {
        onOpenSettings?()
    }

    private var cancellables = Set<AnyCancellable>()

    init(store: HistoryStore, settings: SettingsStore) {
        self.store = store
        self.settings = settings

        store.$items
            .sink { [weak self] newItems in
                self?.objectWillChange.send()
                self?.validateSelection(in: newItems)
            }
            .store(in: &cancellables)

        settings.$hotKey
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var items: [ClipboardItem] { store.items }

    var hasUnpinnedItems: Bool { store.hasUnpinnedItems }

    var hotKeyDisplay: String { settings.hotKey.displayString }

    // MARK: - Показ

    func prepareForShow() {
        selectedID = items.first?.id
        showToken = UUID()
    }

    // MARK: - Навігація

    func moveSelection(by delta: Int) {
        let list = items
        guard !list.isEmpty else { return }
        guard let currentID = selectedID,
              let index = list.firstIndex(where: { $0.id == currentID }) else {
            selectedID = list.first?.id
            return
        }
        let newIndex = min(max(index + delta, 0), list.count - 1)
        selectedID = list[newIndex].id
    }

    func select(_ item: ClipboardItem) {
        selectedID = item.id
    }

    var selectedItem: ClipboardItem? {
        guard let selectedID else { return nil }
        return items.first { $0.id == selectedID }
    }

    // MARK: - Дії

    func pasteSelected() {
        guard let item = selectedItem ?? items.first else {
            NSSound.beep()
            return
        }
        paste(item)
    }

    /// Цифри 1–9: вставити елемент за порядковим номером (1 = перший).
    func paste(atPosition position: Int) {
        let index = position - 1
        guard items.indices.contains(index) else {
            NSSound.beep()
            return
        }
        paste(items[index])
    }

    func paste(_ item: ClipboardItem) {
        onPaste?(item)
    }

    func togglePinSelected() {
        guard let item = selectedItem else { return }
        togglePin(item)
    }

    func togglePin(_ item: ClipboardItem) {
        store.togglePin(id: item.id)
        selectedID = item.id
    }

    func deleteSelected() {
        guard let item = selectedItem else { return }
        delete(item)
    }

    func delete(_ item: ClipboardItem) {
        let list = items
        if item.id == selectedID, let index = list.firstIndex(where: { $0.id == item.id }) {
            // Виділення переходить на сусідній елемент.
            let neighbour = index + 1 < list.count ? list[index + 1] : (index > 0 ? list[index - 1] : nil)
            selectedID = neighbour?.id
        }
        store.delete(id: item.id)
    }

    func clearAll() {
        store.clearUnpinned()
        selectedID = items.first?.id
    }

    private func validateSelection(in newItems: [ClipboardItem]) {
        if let selectedID, newItems.contains(where: { $0.id == selectedID }) {
            return
        }
        selectedID = newItems.first?.id
    }
}
