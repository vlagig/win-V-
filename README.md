# ClipboardManager — буфер обміну для macOS у стилі Win + V

Нативний застосунок для macOS 13+ (Swift 5, SwiftUI + AppKit), без сторонніх бібліотек.
Живе в рядку меню, запам'ятовує все, що ви копіюєте (текст і зображення), і за **⌥V**
показує компактне вікно історії поруч із курсором. Вибраний елемент одразу вставляється
в поле введення, де стоїть текстовий курсор (Telegram, браузер, Notes…), і вже набраний текст не зникає.

---

## 1. Архітектура

```
ClipboardManager/
├── ClipboardManager.xcodeproj        ← готовий проєкт (Xcode 16+)
├── project.yml                       ← запасний варіант: генерація проєкту через XcodeGen
├── Config/
│   ├── Info.plist                    ← LSUIElement = YES (без Dock)
│   └── ClipboardManager.entitlements ← App Sandbox = NO
└── ClipboardManager/
    ├── App/
    │   ├── ClipboardManagerApp.swift ← @main, точка входу SwiftUI
    │   └── AppDelegate.swift         ← збирає всі сервіси, запускає фонову роботу
    ├── Models/
    │   ├── ClipboardItem.swift       ← запис історії (текст / зображення, закріплення, хеш)
    │   └── HotKeyCombo.swift         ← комбінація клавіш (Carbon keyCode + модифікатори)
    ├── Services/
    │   ├── ClipboardMonitor.swift    ← опитування changeCount кожні 0.3 с, фільтр паролів
    │   ├── HistoryStore.swift        ← історія, дедуплікація, JSON + PNG у Application Support
    │   ├── PasteService.swift        ← запис у NSPasteboard + активація застосунку + ⌘V через CGEvent
    │   ├── HotKeyManager.swift       ← глобальна гаряча клавіша (Carbon RegisterEventHotKey)
    │   ├── AccessibilityService.swift← AXIsProcessTrustedWithOptions, відкриття Системних налаштувань
    │   ├── LaunchAtLoginService.swift← автозапуск через SMAppService.mainApp
    │   ├── CaretLocator.swift        ← (опційно) позиція текстового курсора через AX API
    │   └── SettingsStore.swift       ← налаштування в UserDefaults
    ├── Views/
    │   ├── ClipboardPanel.swift      ← NSPanel .nonactivatingPanel + .floating, blur, кути 14 pt
    │   ├── PanelController.swift     ← показ/приховування, позиціонування, клавіатура, клік поза вікном
    │   ├── PanelViewModel.swift      ← вибір, навігація, дії (вставити, закріпити, видалити)
    │   ├── ClipboardHistoryView.swift← заголовок «Буфер обміну», «Очистити все», список, футер
    │   ├── ClipboardCardView.swift   ← картка тексту/зображення, меню «…», кнопка-булавка
    │   ├── StatusBarController.swift ← іконка й меню в рядку меню
    │   ├── SettingsView.swift        ← налаштування (гаряча клавіша, автозапуск, ліміт, дозволи)
    │   ├── HotKeyRecorderView.swift  ← запис нової комбінації
    │   ├── AccessibilityPromptView.swift ← вікно-інструкція для «Універсального доступу»
    │   └── WindowControllers.swift   ← вікна налаштувань та інструкції
    └── Assets.xcassets
```

### Як усе працює

1. **Старт.** `AppDelegate` створює `HistoryStore` (читає історію з диска), запускає `ClipboardMonitor`,
   реєструє ⌥V у `HotKeyManager`, додає іконку в рядок меню, при першому запуску вмикає автозапуск
   (`SMAppService.mainApp.register()`), перевіряє права Accessibility.
2. **Копіювання.** `ClipboardMonitor` кожні 0.3 с порівнює `NSPasteboard.general.changeCount`.
   Якщо змінився — читає зображення (PNG/TIFF) або текст. Дані з типами
   `org.nspasteboard.TransientType` / `ConcealedType` (менеджери паролів) пропускаються.
   Однаковий вміст (SHA-256) не дублюється, а піднімається нагору.
3. **⌥V.** `PanelController` запам'ятовує `NSWorkspace.shared.frontmostApplication`, ставить панель
   біля курсора миші (з корекцією меж екрана) і робить її key-вікном. Панель неактивуюча, тому
   Telegram лишається активним і текстовий курсор у ньому нікуди не дівається.
4. **Вибір** (клік, Enter або 1–9): панель `orderOut`, елемент записується в `NSPasteboard`
   всередині `monitor.performWithoutRecording { }` (без дубліката), попередній застосунок
   активується, і через ~40 мс `CGEvent` надсилає ⌘V — вміст вставляється в позицію курсора.
5. **Збереження.** `~/Library/Application Support/<bundle id>/history.json` + папка `Images/` з PNG.

### Скріншоти, фото та розмір буфера

- Зберігаються: скріншоти в буфер (⌃⇧⌘3/4), скріншоти у файл (⇧⌘3/4/5 — підхоплюються автоматично через Spotlight),
  «Копіювати зображення» з браузера/Фото/Telegram/Preview, а також файли-зображення, скопійовані у Finder (PNG, JPEG, HEIC, GIF, WebP…).
- Налаштування → «Розмір буфера»: максимум записів (10–1000) і місце під зображення (100 МБ – 5 ГБ). Закріплені не видаляються.
- Кнопка ⚙︎ у вікні буфера відкриває налаштування.

### Клавіатура у вікні

| Клавіша | Дія |
|---|---|
| ↑ / ↓ (PageUp / PageDown) | вибір картки з автопрокруткою |
| ↵ Enter | вставити вибрану картку |
| 1–9 | миттєво вставити картку за номером |
| ⌘P | закріпити / відкріпити вибрану |
| ⌫ Delete | видалити вибрану |
| Esc, ⌥V ще раз, клік поза вікном | закрити |

---

## 2. Налаштування в Xcode — покроково

Потрібен **Xcode 16 або новіший** (проєкт використовує синхронізовані папки) і macOS 13+.

### Варіант А — відкрити готовий проєкт (рекомендовано)

1. Розпакуйте архів, наприклад у `~/Developer/ClipboardManager`.
2. Відкрийте `ClipboardManager.xcodeproj`.
3. Виберіть у навігаторі проєкт → таргет **ClipboardManager** → вкладка **Signing & Capabilities**:
   - **Team** — оберіть свою команду (підійде безкоштовний «Personal Team» з вашим Apple ID).
     Це важливо: з підписом «Sign to Run Locally» macOS скидає дозвіл «Універсальний доступ» після кожної перезбірки.
   - **Bundle Identifier** — змініть `com.example.ClipboardManager` на свій, наприклад `com.yourname.ClipboardManager`.
   - **App Sandbox** — має бути **відсутній** (у файлі entitlements він вимкнений: `com.apple.security.app-sandbox = false`).
   - **Hardened Runtime** — можна залишити увімкненим, додаткові галочки не потрібні.
4. Натисніть **⌘R**. Іконка 📋 з'явиться в рядку меню, у Dock застосунку не буде.
5. З'явиться вікно «Потрібен Універсальний доступ» → «Відкрити Системні налаштування» →
   увімкніть **ClipboardManager** у *Системні налаштування → Конфіденційність і безпека → Універсальний доступ*.
   Вікно закриється саме.
6. Скопіюйте що-небудь, поставте курсор у поле Telegram і натисніть **⌥V**.

### Варіант Б — створити новий проєкт вручну

1. Xcode → **File → New → Project… → macOS → App**. Interface: **SwiftUI**, Language: **Swift**,
   Product Name: `ClipboardManager`.
2. Видаліть згенеровані `ContentView.swift` і `ClipboardManagerApp.swift`.
3. Перетягніть папки `App`, `Models`, `Services`, `Views` у групу `ClipboardManager` (галочка «Copy items if needed»).
4. **General → Minimum Deployments → macOS 13.0.**
5. **Signing & Capabilities**: оберіть Team; знайдіть блок **App Sandbox** і натисніть «🗑» (видалити capability).
   Hardened Runtime залиште.
6. **Info** (або Build Settings → *Info.plist Values*): додайте ключ
   **Application is agent (UIElement)** = **YES** (це і є `LSUIElement`).
   Або вкажіть у Build Settings `INFOPLIST_FILE = Config/Info.plist` з цього архіву.
7. **Build Settings → Swift Language Version → Swift 5** (у Xcode 16+ для нових проєктів може стояти Swift 6
   з суворою перевіркою конкурентності — код написано під режим Swift 5).
   Якщо в Build Settings є **Default Actor Isolation = MainActor** (Xcode 26), поставте **nonisolated**.
8. ⌘R.

### Варіант В — XcodeGen

```bash
brew install xcodegen
cd ClipboardManager && xcodegen generate && open ClipboardManager.xcodeproj
```

---

## 3. Чому саме так

- **Чому вимкнено App Sandbox.** У пісочниці macOS забороняє надсилати синтетичні події клавіатури
  (`CGEvent.post`) в інші застосунки, а Accessibility API (позиція курсора) для sandbox-застосунків
  не працює. Без цього вставка ⌘V у Telegram неможлива. Наслідок: застосунок не можна викласти в Mac App Store,
  але для розповсюдження через `.app`/DMG це нормально (так роблять Maccy, Paste, Raycast).
- **Навіщо `LSUIElement`.** Застосунок стає «агентом»: без іконки в Dock і без головного меню,
  лише іконка в рядку меню.
- **Навіщо «Універсальний доступ».** Без нього macOS ігнорує синтетичне ⌘V. Якщо дозволу немає,
  вибраний елемент однаково копіюється в буфер — його можна вставити вручну ⌘V.
- **Чому `.nonactivatingPanel`.** Звичайне вікно активувало б наш застосунок і забрало фокус
  з поля введення. Неактивуюча панель отримує клавіші, але Telegram лишається активним.
- **Чому Carbon `RegisterEventHotKey`.** Це досі єдиний системний спосіб зареєструвати глобальну
  комбінацію без прав Accessibility і без перехоплення всіх клавіш через `CGEventTap`.

## 4. Поради та відомі нюанси

- **Автозапуск** найнадійніше працює, коли застосунок лежить у `/Applications`.
  Product → Archive → Distribute App → Copy App, і перенесіть `.app` у «Програми».
  Пункт «Запускати при вході в систему» є в меню іконки й у налаштуваннях.
- Якщо після перезбірки вставка перестала працювати — у «Універсальному доступі» видаліть
  ClipboardManager кнопкою «−» і додайте знову (так буває, коли змінюється підпис).
- Гарячу клавішу можна змінити: іконка → «Налаштування…» → натисніть поле комбінації і введіть нову.
- Опція «Відкривати біля текстового курсора» ставить вікно поруч із кареткою в застосунках,
  які це повідомляють (Safari, Notes, нативний Telegram для macOS); інакше — біля курсора миші.
