import AppKit
import SwiftUI

final class SettingsWindowController: NSWindowController {
    init(onClearAll: @escaping () -> Void) {
        let window = KeyableWindow(
            contentRect: NSRect(x: 0, y: 0, width: 430, height: 620),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "OneBox 设置"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 430, height: 480)
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: SettingsView(onClearAll: onClearAll) { [weak window] in window?.orderOut(nil) }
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
