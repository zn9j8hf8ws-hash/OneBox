import AppKit
import Combine
import QuartzCore
import SwiftUI

/// 刘海暂存架宿主视图：面板的内容视图，挂 SwiftUI 界面。
final class NotchShelfHostingView: NSHostingView<NotchShelfView> {
    required init(rootView: NotchShelfView) {
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// 刘海暂存架控制器：负责面板位置、展开/收起、全局拖拽发现与数据协调。
@MainActor
final class NotchShelfController: ObservableObject {
    static let expandedContentHeight: CGFloat = 300

    @Published private(set) var isExpanded = false
    @Published private(set) var notchHeight: CGFloat = 32
    @Published private(set) var receivingCount = 0
    @Published var selectedIDs: Set<UUID> = []
    @Published var isDraggingOut = false
    @Published var message: String?

    let store: NotchShelfStore

    private var panel: KeyablePanel?
    private var hostingView: NotchShelfHostingView?
    private var layout: NotchLayout?
    private var monitor: NotchDragMonitor?
    private var screenObserver: NSObjectProtocol?
    private var keyMonitor: Any?
    private var collapseWork: DispatchWorkItem?
    private var messageWork: DispatchWorkItem?
    private var hoverInside = false
    private var dragHoverExpanded = false
    private var dragPasteboardActive = false
    private var started = false
    private var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "notchShelfEnabled") as? Bool ?? true
    }

    init(store: NotchShelfStore? = nil) {
        self.store = store ?? NotchShelfStore()
    }

    // MARK: - 生命周期

    func start() {
        guard !started else { return }
        started = true
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.relayout()
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, self.isExpanded, self.panel?.isKeyWindow == true else {
                return event
            }
            self.collapse(reason: "esc")
            return nil
        }
        applyEnabledState()
    }

    func stop() {
        monitor?.stop()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        screenObserver = nil
        keyMonitor = nil
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
        started = false
    }

    /// 设置里开关“启用刘海暂存架”或屏幕变化后调用
    func applyEnabledState() {
        guard started else { return }
        if isEnabled {
            if monitor == nil {
                let mon = NotchDragMonitor()
                mon.onMouseDown = { [weak self] point in self?.handleMouseDown(point) }
                mon.onDragBegan = { [weak self] info in self?.handleDragBegan(info) }
                mon.onDragMoved = { [weak self] point in self?.handleDragMoved(point) }
                mon.onDragEnded = { [weak self] in self?.handleDragEnded() }
                monitor = mon
            }
            monitor?.start()
            relayout()
        } else {
            monitor?.stop()
            collapseWork?.cancel()
            collapseWork = nil
            isExpanded = false
            panel?.orderOut(nil)
        }
        NotchDebugLog.shared.log("applyEnabledState enabled=\(isEnabled)")
    }

    // MARK: - 布局

    private func relayout() {
        let newLayout = NotchGeometry.layout()
        layout = newLayout
        guard let newLayout, isEnabled else {
            panel?.orderOut(nil)
            NotchDebugLog.shared.log("no notch screen, shelf disabled")
            return
        }
        notchHeight = newLayout.notchRect.height
        ensurePanel()
        guard let panel else { return }
        let frame = isExpanded ? expandedFrame(newLayout) : collapsedFrame(newLayout)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        NotchDebugLog.shared.log(
            "relayout notch=\(Int(newLayout.notchRect.width))x\(Int(newLayout.notchRect.height)) screen=\(Int(newLayout.screen.frame.width))x\(Int(newLayout.screen.frame.height))"
        )
    }

    private func ensurePanel() {
        guard panel == nil else { return }
        let p = KeyablePanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 8)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.isMovable = false
        p.animationBehavior = .none
        p.becomesKeyOnlyIfNeeded = false
        let host = NotchShelfHostingView(rootView: NotchShelfView(controller: self, store: store))
        hostingView = host
        p.contentView = host
        panel = p
    }

    private func collapsedFrame(_ layout: NotchLayout) -> NSRect {
        layout.notchRect
    }

    private func expandedFrame(_ layout: NotchLayout) -> NSRect {
        let screen = layout.screen.frame
        let width = max(380, layout.notchRect.width + 160)
        let height = layout.notchRect.height + Self.expandedContentHeight
        var x = layout.notchRect.midX - width / 2
        x = max(screen.minX + 8, min(x, screen.maxX - width - 8))
        let top = layout.notchRect.maxY
        return NSRect(x: x, y: top - height, width: width, height: height)
    }

    // MARK: - 展开 / 收起

    private func expand(reason: String) {
        guard isEnabled, let layout, let panel, !isExpanded else { return }
        isExpanded = true
        dragHoverExpanded = (reason == "dragHover")
        store.refreshAvailability()
        NotchDebugLog.shared.log("expand reason=\(reason)")
        animate(panel, to: expandedFrame(layout))
        panel.orderFrontRegardless()
        if reason == "click" {
            panel.makeKey()
        }
    }

    func collapse(reason: String) {
        guard isExpanded, let panel, let layout else { return }
        collapseWork?.cancel()
        collapseWork = nil
        isExpanded = false
        dragHoverExpanded = false
        selectedIDs.removeAll()
        NotchDebugLog.shared.log("collapse reason=\(reason)")
        animate(panel, to: collapsedFrame(layout))
        panel.resignKey()
    }

    private func animate(_ panel: NSWindow, to frame: NSRect) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = isExpanded ? 0.22 : 0.16
            context.timingFunction = CAMediaTimingFunction(name: isExpanded ? .easeOut : .easeIn)
            panel.animator().setFrame(frame, display: true)
        }
    }

    private func scheduleCollapse(reason: String, delay: TimeInterval) {
        collapseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isExpanded, self.receivingCount == 0, !self.isDraggingOut else { return }
            self.collapse(reason: reason)
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - 鼠标 / 拖拽事件

    private func handleMouseDown(_ point: CGPoint) {
        guard isEnabled, let layout else { return }
        if isExpanded {
            if let panel, !panel.frame.contains(point) {
                collapse(reason: "clickOutside")
            }
        } else if layout.notchRect.contains(point) {
            expand(reason: "click")
        }
    }

    private func handleDragBegan(_ info: NotchDragMonitor.DragInfo) {
        guard isEnabled, !isDraggingOut else { return }
        dragPasteboardActive = NotchDropTypes.isImportable(info.types)
        NotchDebugLog.shared.log("drag importable=\(dragPasteboardActive)")
    }

    private func handleDragMoved(_ point: CGPoint) {
        guard dragPasteboardActive, !isDraggingOut, !isExpanded, let layout else { return }
        if layout.triggerRect.contains(point) {
            expand(reason: "dragHover")
        }
    }

    private func handleDragEnded() {
        dragPasteboardActive = false
        if isExpanded, dragHoverExpanded, receivingCount == 0 {
            scheduleCollapse(reason: "dragEndedWithoutDrop", delay: 0.35)
        }
    }

    func shelfHoverChanged(_ inside: Bool) {
        hoverInside = inside
        if inside {
            collapseWork?.cancel()
            collapseWork = nil
        } else {
            scheduleCollapse(reason: "hoverExit", delay: 0.6)
        }
    }

    func cardHoverChanged(inside: Bool) {}

    // MARK: - 卡片操作

    func openItem(_ item: NotchShelfItem) {
        if item.unavailable {
            store.refreshAvailability()
            if let refreshed = store.items.first(where: { $0.id == item.id }), refreshed.unavailable {
                showMessage("原文件已不可访问")
            } else {
                showMessage("原文件已恢复")
            }
            return
        }
        switch item.kind {
        case .file:
            if let path = item.externalPath {
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
        case .image:
            if let url = store.storedURL(for: item) {
                NSWorkspace.shared.open(url)
            }
        case .link:
            if let string = item.urlString, let url = URL(string: string) {
                NSWorkspace.shared.open(url)
            }
        case .text:
            if let text = item.text {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                showMessage("已复制文字")
            }
        }
    }

    func removeItem(_ id: UUID) {
        store.remove(id)
        selectedIDs.remove(id)
        store.refreshAvailability()
    }

    func clearShelf() {
        store.clearAll()
        selectedIDs.removeAll()
    }

    func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    func showMessage(_ text: String) {
        message = text
        messageWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.message = nil }
        messageWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
    }
}