import AppKit

/// 全局拖拽发现：只监听左键按下 / 拖动 / 抬起三种鼠标事件（不需要辅助功能权限），
/// 用 8pt 位移阈值 + `NSPasteboard(name: .drag)` 的 changeCount 变化判断“真的在拖东西”。
/// 它只负责发现和触发，不读取数据、不接收文件。
@MainActor
final class NotchDragMonitor {
    struct DragInfo {
        let types: [String]
        let itemCount: Int
        let changeCount: Int
    }

    var onDragBegan: ((DragInfo) -> Void)?
    var onDragMoved: ((CGPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    /// 任何左键按下（含普通点击），用于“点外面收起”
    var onMouseDown: ((CGPoint) -> Void)?

    private(set) var isDragging = false

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var isMouseDown = false
    private var downPoint = CGPoint.zero
    private var baselineChangeCount = 0
    private var lastMoveLog: TimeInterval = 0

    private let threshold: CGFloat = 8

    func start() {
        guard globalMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
            return event
        }
        NotchDebugLog.shared.log("monitor started (global+local, left mouse only)")
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        isMouseDown = false
        isDragging = false
        NotchDebugLog.shared.log("monitor stopped")
    }

    private func handle(_ event: NSEvent) {
        let point = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            isMouseDown = true
            isDragging = false
            downPoint = point
            baselineChangeCount = NSPasteboard(name: .drag).changeCount
            onMouseDown?(point)

        case .leftMouseDragged:
            guard isMouseDown else { return }
            if !isDragging {
                guard hypot(point.x - downPoint.x, point.y - downPoint.y) >= threshold else { return }
                let pasteboard = NSPasteboard(name: .drag)
                let types = pasteboard.types ?? []
                guard pasteboard.changeCount != baselineChangeCount, !types.isEmpty else { return }
                isDragging = true
                let info = DragInfo(
                    types: types.map(\.rawValue),
                    itemCount: pasteboard.pasteboardItems?.count ?? 0,
                    changeCount: pasteboard.changeCount
                )
                NotchDebugLog.shared.log(
                    "drag begin items=\(info.itemCount) change=\(info.changeCount) types=\(info.types.joined(separator: ","))"
                )
                onDragBegan?(info)
            }
            if event.timestamp - lastMoveLog >= 0.2 {
                lastMoveLog = event.timestamp
                NotchDebugLog.shared.log("drag move \(Int(point.x)),\(Int(point.y))")
            }
            onDragMoved?(point)

        case .leftMouseUp:
            guard isMouseDown else { return }
            isMouseDown = false
            if isDragging {
                isDragging = false
                NotchDebugLog.shared.log("drag end at \(Int(point.x)),\(Int(point.y))")
                onDragEnded?()
            }

        default:
            break
        }
    }
}