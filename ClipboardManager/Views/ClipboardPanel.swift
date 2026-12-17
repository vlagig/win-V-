import AppKit

/// Плаваюча панель, що НЕ активує наш застосунок (`.nonactivatingPanel`).
/// Завдяки цьому Telegram/браузер лишається активним і не втрачає позицію текстового курсора,
/// а панель при цьому отримує натискання клавіш (стрілки, Enter, цифри, Esc).
final class ClipboardPanel: NSPanel {
    static let cornerRadius: CGFloat = 14

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        // Показ на всіх робочих столах і поверх повноекранних застосунків.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Контейнер із нативним розмиттям і скругленими кутами (14 pt).
    static func makeBlurContainer(size: NSSize) -> NSVisualEffectView {
        let view = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        view.material = .popover            // адаптується до світлої/темної теми
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.maskImage = roundedMask(cornerRadius: cornerRadius)
        view.autoresizingMask = [.width, .height]
        return view
    }

    private static func roundedMask(cornerRadius: CGFloat) -> NSImage {
        let edge = cornerRadius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        image.resizingMode = .stretch
        return image
    }
}
