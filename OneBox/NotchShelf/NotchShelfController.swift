import AppKit
import Combine
import QuartzCore
import SwiftUI

/// 刘海暂存架宿主视图：面板的内容视图，挂 SwiftUI 界面，同时充当原生 NSDraggingDestination。
final class NotchShelfHostingView: NSHostingView<NotchShelfView> {
    var onDropPasteboard: ((NSPasteboard) -> Bool)?
    var onDragEnter: (() -> Void)?
    var onDragExit: (() -> Void)?
    var onHoverChange: ((Bool) -> Void)?
    private var hoverTracking: NSTrackingArea?

    required init(rootView: NotchShelfView) {
        super.init(rootView: rootView)
        registerForDraggedTypes(NotchDropTypes.dropTypes)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
        super.mouseEntered(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
        super.mouseExited(with: event)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let types = sender.draggingPasteboard.types ?? []
        guard NotchDropTypes.isImportable(types) else { return [] }
        onDragEnter?()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let types = sender.draggingPasteboard.types ?? []
        return NotchDropTypes.isImportable(types) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragExit?()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let types = sender.draggingPasteboard.types ?? []
        return NotchDropTypes.isImportable(types)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDropPasteboard?(sender.draggingPasteboard) ?? false
    }
}

/// 刘海暂存架控制器：负责面板位置、展开/收起、全局拖拽发现与数据协调。
@MainActor
final class NotchShelfController: ObservableObject {
    static let expandedContentHeight: CGFloat = 300

    @Published private(set) var isExpanded = false
    @Published private(set) var notchHeight: CGFloat = 32
    @Published private(set) var notchWidth: CGFloat = 220
    @Published var receivingCount = 0
    @Published var selectedIDs: Set<UUID> = []
    @Published var focusedID: UUID?
    @Published var isDraggingOut = false
    @Published var message: String?

    let store: NotchShelfStore
    private let quickLookController = QuickLookController()
    /// 上一次为 QuickLook 生成的临时预览文件，下次预览时清掉，避免堆积；每次都用新文件名防止 QuickLook 复用旧内容
    private var previewTempFile: URL?

    private var panel: KeyablePanel?
    private var hostingView: NotchShelfHostingView?
    private var layout: NotchLayout?
    private var monitor: NotchDragMonitor?
    private var screenObserver: NSObjectProtocol?
    private var keyMonitor: Any?
    private var collapseWork: DispatchWorkItem?
    private var messageWork: DispatchWorkItem?
    private var dropHandler: NotchShelfDropHandler?
    private var hoverInside = false
    private var dragHoverExpanded = false
    private var dragPasteboardActive = false
    private var started = false
    private var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "notchShelfEnabled") as? Bool ?? true
    }
    /// 鼠标离开后是否自动收起（点外面和 Esc 始终有效）
    private var autoCollapseEnabled: Bool {
        UserDefaults.standard.object(forKey: "notchShelfAutoCollapseEnabled") as? Bool ?? true
    }
    /// 收起延时（秒），设置里 0.3 / 0.6 / 1.0 / 1.5，默认 0.6
    private var collapseDelay: TimeInterval {
        let value = UserDefaults.standard.double(forKey: "notchShelfCollapseDelay")
        return value > 0 ? value : 0.6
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
        dropHandler = NotchShelfDropHandler(controller: self)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isExpanded, self.panel?.isKeyWindow == true else { return event }
            if event.keyCode == 53 {
                self.collapse(reason: "esc")
                return nil
            }
            if event.keyCode == 49, let id = self.focusedID ?? self.selectedIDs.first {
                self.preview(itemID: id)
                return nil
            }
            return event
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
        notchWidth = newLayout.notchRect.width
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
        host.onDragEnter = { [weak self] in self?.dropDragEntered() }
        host.onDragExit = { [weak self] in self?.dropDragExited() }
        host.onDropPasteboard = { [weak self] pasteboard in self?.handleDrop(pasteboard: pasteboard) ?? false }
        host.onHoverChange = { [weak self] inside in self?.shelfHoverChanged(inside) }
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
        focusedID = nil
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

    private var isMouseInsidePanel: Bool {
        guard let panel else { return false }
        return panel.frame.contains(NSEvent.mouseLocation)
    }

    private func scheduleCollapse(reason: String, delay: TimeInterval) {
        if !autoCollapseEnabled,
           reason == "hoverExit" || reason == "dropExited" || reason == "receiveDone" || reason == "dragOutEnded" {
            return
        }
        collapseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isExpanded, self.receivingCount == 0, !self.isDraggingOut else { return }
            // 以鼠标实际位置为准：还在面板上就不收，等鼠标离开时跟踪区会再次触发
            guard !self.isMouseInsidePanel else { return }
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
            scheduleCollapse(reason: "dragEndedWithoutDrop", delay: collapseDelay)
        }
    }

    // MARK: - 原生拖放接收

    private func dropDragEntered() {
        collapseWork?.cancel()
        collapseWork = nil
        NotchDebugLog.shared.log("drop entered")
    }

    private func dropDragExited() {
        NotchDebugLog.shared.log("drop exited")
        if isExpanded, receivingCount == 0, !isDraggingOut {
            scheduleCollapse(reason: "dropExited", delay: collapseDelay)
        }
    }

    private func handleDrop(pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        guard NotchDropTypes.isImportable(types) else { return false }
        guard let dropHandler else { return false }
        if !isExpanded {
            expand(reason: "drop")
        }
        // 拖入成功：取消“拖完没收住就收起”的定时，让面板保持展开看结果
        dragPasteboardActive = false
        dragHoverExpanded = false
        collapseWork?.cancel()
        collapseWork = nil
        let handled = dropHandler.handleDrop(pasteboard: pasteboard)
        NotchDebugLog.shared.log("drop handled=\(handled)")
        if handled {
            // A 方案：拖入完成后面板自己成为键盘窗口（不激活 OneBox），Esc 才能收起
            panel?.makeKey()
        } else {
            showMessage("这次拖拽里没有可接收的内容")
        }
        return handled
    }

    /// 文件承诺每完成一个就调用；全部收完且鼠标不在面板上时按规则延迟收起
    func promiseReceiveDidFinish() {
        if receivingCount == 0, isExpanded, !isDraggingOut {
            scheduleCollapse(reason: "receiveDone", delay: collapseDelay)
        }
    }

    func shelfHoverChanged(_ inside: Bool) {
        hoverInside = inside
        if inside {
            collapseWork?.cancel()
            collapseWork = nil
        } else if isExpanded {
            scheduleCollapse(reason: "hoverExit", delay: collapseDelay)
        }
    }

    func cardHoverChanged(inside: Bool) {}

    // MARK: - 点击 / 拖出

    /// 单击图标：选中（⌘点击加选/减选）。打开靠双击或右键菜单，空格预览。
    func handleIconClick(itemID: UUID?, command: Bool) {
        guard let itemID, store.items.contains(where: { $0.id == itemID }) else { return }
        if command {
            toggleSelection(itemID)
            focusedID = selectedIDs.contains(itemID) ? itemID : selectedIDs.first
        } else {
            selectedIDs = [itemID]
            focusedID = itemID
        }
    }

    // MARK: - 空格预览

    func preview(itemID: UUID) {
        guard let item = store.items.first(where: { $0.id == itemID }) else { return }
        preview(item)
    }

    func preview(_ item: NotchShelfItem) {
        switch item.kind {
        case .file:
            guard let path = store.filePath(for: item), FileManager.default.fileExists(atPath: path) else {
                store.refreshAvailability()
                showMessage("原文件已不可访问")
                return
            }
            quickLookController.show(urls: [URL(fileURLWithPath: path)])

        case .image:
            guard let url = store.storedURL(for: item) else { return }
            quickLookController.show(urls: [url])

        case .text:
            guard let text = item.text else { return }
            let url = makePreviewTempURL(ext: "txt")
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                showMessage("预览失败")
                return
            }
            quickLookController.show(urls: [url])

        case .link:
            guard let string = item.urlString else { return }
            let url = makePreviewTempURL(ext: "html")
            let html = """
            <!doctype html><html><head><meta charset="utf-8"></head>
            <body style="font-family:-apple-system,sans-serif;padding:28px;">
            <h2 style="margin:0 0 10px;">\(Self.escapeHTML(item.title))</h2>
            <p style="word-break:break-all;"><a href="\(Self.escapeHTML(string))">\(Self.escapeHTML(string))</a></p>
            </body></html>
            """
            do {
                try html.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                showMessage("预览失败")
                return
            }
            quickLookController.show(urls: [url])
        }
    }

    private func makePreviewTempURL(ext: String) -> URL {
        if let old = previewTempFile {
            try? FileManager.default.removeItem(at: old)
        }
        let url = AppPaths.notchShelfTmpDirectory.appendingPathComponent("preview-\(UUID().uuidString).\(ext)")
        previewTempFile = url
        return url
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// 组装要拖出的项目：按在已选中的卡片上就拖整组，否则只拖这一张
    func makeDraggingItems(for itemID: UUID, anchorView: NSView) -> [NSDraggingItem]? {
        var targets: [NotchShelfItem]
        if selectedIDs.contains(itemID) {
            targets = store.items.filter { selectedIDs.contains($0.id) && !$0.unavailable }
        } else {
            targets = store.items.filter { $0.id == itemID && !$0.unavailable }
        }
        guard !targets.isEmpty else { return nil }
        targets = targets.sorted { $0.createdAt < $1.createdAt }
        return NotchDragPayload.draggingItems(for: targets, store: store, anchorView: anchorView)
    }

    func dragOutDidBegin(itemCount: Int) {
        isDraggingOut = true
        collapseWork?.cancel()
        collapseWork = nil
        NotchDebugLog.shared.log("dragOut begin items=\(itemCount)")
    }

    func dragOutDidEnd(operation: NSDragOperation) {
        isDraggingOut = false
        NotchDebugLog.shared.log("dragOut end operation=\(operation.rawValue)")
        // 拖出取消或失败时卡片原样保留；鼠标已离开就按规则收起（位置在 scheduleCollapse 里再确认）
        if isExpanded, receivingCount == 0 {
            scheduleCollapse(reason: "dragOutEnded", delay: collapseDelay)
        }
    }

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
            if let path = store.filePath(for: item) {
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
        if focusedID == id { focusedID = selectedIDs.first }
        store.refreshAvailability()
    }

    func clearShelf() {
        store.clearAll()
        selectedIDs.removeAll()
        focusedID = nil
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