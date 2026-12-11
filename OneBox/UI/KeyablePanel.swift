import AppKit

final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 无边框普通窗口默认 canBecomeKey=false，键盘事件进不来、控件画成灰的。
/// 常用语与设置窗用这个，才能收 Esc、显示活跃态。
final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
