import AppKit
import SwiftUI

final class SettingsWindowController: NSWindowController {
    init(onClearAll: @escaping () -> Void, onClearShelf: @escaping () -> Void, shelfStore: NotchShelfStore?) {
        let window = KeyableWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "OneBox 设置"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 640, height: 460)
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: SettingsView(
                onClearAll: onClearAll,
                onClearShelf: onClearShelf,
                onClose: { [weak window] in window?.orderOut(nil) },
                shelfStore: shelfStore
            )
        )
        window.orderOut(nil)
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
