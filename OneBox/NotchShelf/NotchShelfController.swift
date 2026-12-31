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
    @Published private(set) var isAnimating = false
    @Published var anim = NotchShelfAnimSnapshot()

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

    // MARK: - 动效状态
    static let slimeDripMargin: CGFloat = 46
    var animationStyleSetting: NotchShelfAnimationStyle { NotchShelfAnimationStyle.current }
    var expandedContentWidth: CGFloat { max(380, notchWidth + 160) }
    var expandedContentHeight: CGFloat { notchHeight + Self.expandedContentHeight }

    private var animStyle: NotchShelfAnimationStyle = .slime
    private var animOpening = false
    private var animFast = false
    private var animTimer: Timer?
    private var lastTickTime: CFTimeInterval = 0
    private var visualPanelFrame: NSRect = .zero

    private var bodyW: CGFloat = 0
    private var bodyH: CGFloat = 0
    private var velW: CGFloat = 0
    private var velH: CGFloat = 0
    private var targetW: CGFloat = 0
    private var targetH: CGFloat = 0

    private var fastFromW: CGFloat = 0
    private var fastFromH: CGFloat = 0
    private var fastElapsed: Double = 0

    private var glossT: Double = -1
    private var flashT: Double = -1
    private var scriptT: Double = 0
    private var scriptFlashed = false
    private var snapScriptActive = false

    private struct DripState {
        var radius: CGFloat
        var frac: CGFloat
        var k: CGFloat
        var zetaMul: CGFloat
        var y: CGFloat
        var vy: CGFloat
    }
    private var dripState: [DripState] = []

    private struct SplashState {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var radius: CGFloat
        var life: Double
        var maxLife: Double
    }
    private var splashState: [SplashState] = []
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
        stopAnimTimer()
        isAnimating = false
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
            stopAnimTimer()
            isAnimating = false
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
        if !isAnimating {
            let frame: NSRect
            if isExpanded {
                let w = max(380, newLayout.notchRect.width + 160)
                let h = newLayout.notchRect.height + Self.expandedContentHeight
                frame = windowFrame(width: w, height: h, layout: newLayout, style: NotchShelfAnimationStyle.current)
                visualPanelFrame = visualFrame(width: w, height: h, layout: newLayout)
            } else {
                frame = collapsedFrame(newLayout)
                visualPanelFrame = frame
            }
            panel.setFrame(frame, display: true)
        }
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
        startAnimation(opening: true, fast: reason == "dragHover", layout: layout)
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
        startAnimation(opening: false, fast: false, layout: layout)
        panel.resignKey()
    }

    private func expandedWidth(_ layout: NotchLayout) -> CGFloat {
        max(380, layout.notchRect.width + 160)
    }

    private func expandedHeight(_ layout: NotchLayout) -> CGFloat {
        layout.notchRect.height + Self.expandedContentHeight
    }

    private func panelX(forWidth width: CGFloat, layout: NotchLayout) -> CGFloat {
        let screen = layout.screen.frame
        var x = layout.notchRect.midX - width / 2
        x = max(screen.minX + 8, min(x, screen.maxX - width - 8))
        return x
    }

    private func windowFrame(width: CGFloat, height: CGFloat, layout: NotchLayout, style: NotchShelfAnimationStyle) -> NSRect {
        let margin: CGFloat = (style == .slime && !animFast && (isExpanded || isAnimating)) ? Self.slimeDripMargin : 0
        let x = panelX(forWidth: width, layout: layout)
        let top = layout.notchRect.maxY
        return NSRect(x: x, y: top - height - margin, width: width, height: height + margin)
    }

    private func visualFrame(width: CGFloat, height: CGFloat, layout: NotchLayout) -> NSRect {
        let x = panelX(forWidth: width, layout: layout)
        let top = layout.notchRect.maxY
        return NSRect(x: x, y: top - height, width: width, height: height)
    }

    // MARK: - 动效引擎

    private func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        max(lo, min(hi, v))
    }

    private func easeOutCubic(_ p: CGFloat) -> CGFloat { 1 - pow(1 - p, 3) }
    private func easeInCubic(_ p: CGFloat) -> CGFloat { p * p * p }
    private func easeOutBack(_ p: CGFloat, _ s: CGFloat) -> CGFloat {
        let q = p - 1
        return 1 + (s + 1) * q * q * q + s * q * q
    }

    private func ensureAnimTimer() {
        guard animTimer == nil else { return }
        lastTickTime = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 90.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickAnimation() }
        }
        RunLoop.main.add(timer, forMode: .common)
        animTimer = timer
    }

    private func stopAnimTimer() {
        animTimer?.invalidate()
        animTimer = nil
    }

    private func makeDripStates() {
        let defs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (15, -0.32, 120, 0.86),
            (19, -0.10, 95, 0.72),
            (13, 0.14, 140, 0.95),
            (17, 0.34, 105, 0.78)
        ]
        dripState = defs.map { (r, frac, k, zetaMul) in
            DripState(radius: r, frac: frac, k: k, zetaMul: zetaMul, y: bodyH - r * 0.95, vy: 0)
        }
    }

    private func spawnSplashes(_ count: Int) {
        let bottom = bodyH
        for _ in 0..<count {
            let dir = CGFloat.random(in: -1...1)
            splashState.append(SplashState(
                x: bodyW / 2 + CGFloat.random(in: -0.28...0.28) * bodyW,
                y: bottom - 6,
                vx: dir * 150 + CGFloat.random(in: -30...30),
                vy: 90 + CGFloat.random(in: 0...170),
                radius: 5 + CGFloat.random(in: 0...5),
                life: 0,
                maxLife: 0.45 + Double.random(in: 0...0.22)
            ))
        }
    }

    private func startAnimation(opening: Bool, fast: Bool, layout: NotchLayout) {
        let style = NotchShelfAnimationStyle.current
        let W0 = layout.notchRect.width, H0 = layout.notchRect.height
        let W1 = expandedWidth(layout), H1 = expandedHeight(layout)
        let wasAnimating = isAnimating

        animStyle = style
        animOpening = opening
        animFast = fast
        targetW = opening ? W1 : W0
        targetH = opening ? H1 : H0

        if !wasAnimating {
            bodyW = opening ? W0 : W1
            bodyH = opening ? H0 : H1
            velW = 0
            velH = 0
        } else {
            // 中途反向：从当前尺寸继续，不跳变
            if animFast {
                fastFromW = bodyW
                fastFromH = bodyH
                fastElapsed = 0
            }
        }
        fastFromW = bodyW
        fastFromH = bodyH
        fastElapsed = 0

        glossT = (opening && style == .squeeze) ? 0 : -1
        flashT = -1
        scriptT = 0
        scriptFlashed = false
        snapScriptActive = (style == .snap && !fast)
        if style == .slime && !fast {
            if dripState.isEmpty || !wasAnimating { makeDripStates() }
            if !opening && wasAnimating {
                // 收起时保留现有滴的状态即可
            }
        } else {
            dripState = []
        }

        isAnimating = true
        ensureAnimTimer()
    }

    private func applyDropKick() {
        guard isExpanded, let layout else { return }
        let W1 = expandedWidth(layout), H1 = expandedHeight(layout)
        if !isAnimating {
            animStyle = NotchShelfAnimationStyle.current
            animOpening = true
            animFast = false
            targetW = W1
            targetH = H1
            bodyW = W1
            bodyH = H1
            velW = 0
            velH = 0
            snapScriptActive = false
            isAnimating = true
            if animStyle == .slime { makeDripStates() }
        }
        switch animStyle {
        case .slime:
            velH -= 260
            velW += 150
            spawnSplashes(4)
        case .squeeze:
            velH -= 110
            velW += 70
        case .unroll:
            velH -= 110
            velW += 60
        case .ink:
            velH -= 90
            velW += 50
        case .snap:
            velH -= 60
            velW += 35
            flashT = 0
            snapScriptActive = false
        }
        ensureAnimTimer()
    }

    private func tickAnimation() {
        guard isAnimating, let layout, let panel else {
            stopAnimTimer()
            return
        }
        let now = CACurrentMediaTime()
        let dt = min(0.033, max(0.001, now - lastTickTime))
        lastTickTime = now

        let W0 = layout.notchRect.width, H0 = layout.notchRect.height
        let W1 = expandedWidth(layout), H1 = expandedHeight(layout)

        var snap = NotchShelfAnimSnapshot()
        var finished = false
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1

        if animFast {
            // 拖拽经过等快速展开：无弹
            let dur: Double = animOpening ? 0.14 : 0.12
            fastElapsed += dt
            let p = clamp(CGFloat(fastElapsed / dur), 0, 1)
            if animOpening {
                let q = easeOutCubic(p)
                bodyW = fastFromW + (W1 - fastFromW) * q
                bodyH = fastFromH + (H1 - fastFromH) * q
            } else {
                let q = easeInCubic(p)
                bodyW = fastFromW + (W0 - fastFromW) * q
                bodyH = fastFromH + (H0 - fastFromH) * q
            }
            let openP = clamp((bodyH - H0) / max(1, H1 - H0), 0, 1)
            snap.cornerRadius = 8 + 14 * openP
            snap.contentAlpha = openP
            snap.contentOffsetY = 0
            finished = p >= 1
        } else if animStyle == .snap {
            if snapScriptActive {
                scriptT += dt
                if animOpening {
                    let dur = 0.22
                    let p = clamp(CGFloat(scriptT / dur), 0, 1)
                    let hf: CGFloat
                    let wf: CGFloat
                    if p < 0.45 {
                        let q = p / 0.45
                        hf = easeOutCubic(q) * 0.96
                        wf = easeOutCubic(clamp(p / 0.62, 0, 1)) * 0.97
                    } else {
                        let q = (p - 0.45) / 0.55
                        hf = 0.96 + 0.04 * easeOutBack(q, 0.28)
                        wf = 0.97 + 0.03 * easeOutCubic(q)
                    }
                    bodyW = W0 + (W1 - W0) * wf
                    bodyH = H0 + (H1 - H0) * hf
                    if p > 0.66 && !scriptFlashed {
                        scriptFlashed = true
                        flashT = 0
                    }
                    if p >= 1 {
                        bodyW = W1
                        bodyH = H1
                        snapScriptActive = false
                        finished = true
                    }
                } else {
                    let dur = 0.13
                    let p = clamp(CGFloat(scriptT / dur), 0, 1)
                    let q = easeInCubic(p)
                    bodyW = W1 + (W0 - W1) * q
                    bodyH = H1 + (H0 - H1) * q
                    if p >= 1 {
                        bodyW = W0
                        bodyH = H0
                        snapScriptActive = false
                        finished = true
                    }
                }
                velW = 0
                velH = 0
            } else {
                // 落文件后的微弹（临界阻尼，不来回晃）
                let k: CGFloat = 260
                let c: CGFloat = 2 * sqrt(k) * 1.0
                stepSpring(&bodyW, &velW, targetW, k, c, dt)
                stepSpring(&bodyH, &velH, targetH, k, c, dt)
                bodyW = clamp(bodyW, W0 * 0.98, W1 * 1.03)
                bodyH = clamp(bodyH, H0 * 0.96, H1 * 1.03)
                finished = abs(bodyW - targetW) < 0.12 && abs(velW) < 1.0
                    && abs(bodyH - targetH) < 0.12 && abs(velH) < 1.0
            }
            let openP = clamp((bodyH - H0) / max(1, H1 - H0), 0, 1)
            snap.cornerRadius = 8 + 14 * openP
            snap.contentAlpha = clamp(openP * 1.5, 0, 1)
            snap.contentOffsetY = (1 - openP) * -6
        } else {
            // 弹簧类：史莱姆 / 高光挤压 / 卷轴 / 墨滴
            let zeta: CGFloat
            let squash: CGFloat
            switch animStyle {
            case .slime: zeta = 0.53; squash = 1.0
            case .squeeze: zeta = 0.78; squash = 0.9
            case .unroll: zeta = 0.92; squash = 0.5
            case .ink: zeta = 0.85; squash = 0.3
            default: zeta = 1.0; squash = 0.5
            }
            let k: CGFloat = 260
            let c: CGFloat = 2 * sqrt(k) * zeta
            stepSpring(&bodyW, &velW, targetW, k, c, dt)
            stepSpring(&bodyH, &velH, targetH, k, c, dt)

            if animStyle == .slime && bodyH > H1 * 1.12 { bodyH = H1 * 1.12; velH *= -0.25 }
            if animStyle == .slime && bodyH < H0 * 0.90 { bodyH = H0 * 0.90; velH *= -0.25 }
            if bodyH > H1 * 1.12 { bodyH = H1 * 1.12; velH *= -0.25 }
            if bodyH < H0 * 0.90 { bodyH = H0 * 0.90; velH *= -0.25 }
            if bodyW > W1 * 1.10 { bodyW = W1 * 1.10; velW *= -0.25 }
            if bodyW < W0 * 0.94 { bodyW = W0 * 0.94; velW *= -0.2 }

            let stretch = clamp((velH / 1400) * 0.7 * squash + (velW / 1400) * 0.3 * squash, -0.12, 0.13)
            scaleX = 1 - stretch * 0.55
            scaleY = 1 + stretch * 0.22

            let openP = clamp((bodyH - H0) / max(1, H1 - H0), 0, 1.08)
            let openClamped = clamp(openP, 0, 1)
            snap.cornerRadius = 8 + 14 * openClamped

            let contentAlpha: CGFloat
            switch animStyle {
            case .unroll: contentAlpha = clamp(openP * 3.0, 0, 1)
            default: contentAlpha = clamp(openP * 1.5, 0, 1)
            }
            snap.contentAlpha = contentAlpha
            let contentSlide: CGFloat = (animStyle == .unroll) ? 0 : -6
            snap.contentOffsetY = (1 - openClamped) * contentSlide
            var csx = 1 - stretch * 0.25
            var csy = 1 + stretch * 0.18
            if animStyle == .squeeze {
                let cs = clamp(0.90 + 0.10 * openClamped + max(0, openP - 1) * 0.9, 0.90, 1.055)
                csy *= cs
                csx *= 1 / sqrt(cs)
            }
            snap.contentScaleX = csx
            snap.contentScaleY = csy

            // 高光扫过
            if glossT >= 0 {
                glossT += Double(dt)
                let gp = clamp(CGFloat(glossT / 0.46), 0, 1)
                snap.glossOpacity = sin(.pi * gp) * 0.95
                snap.glossCenterY = -150 + (H1 + 300) * gp
                if glossT >= 0.46 { glossT = -1 }
            }

            // 墨滴圆形扩散
            if animStyle == .ink {
                let baseR = hypot(W0 / 2, H0) + 4
                let endR = hypot(W1 / 2, H1) + 20
                snap.inkRadius = baseR + (endR - baseR) * openClamped
            }

            // 卷轴卷边
            var rollMoving = false
            if animStyle == .unroll {
                let speed = abs(velH) * 0.6 + abs(velW) * 0.25
                let ra = clamp(speed / 420, 0, 0.92)
                snap.rollOpacity = ra
                if ra > 0.02 { rollMoving = true }
            }

            let settledW = abs(bodyW - targetW) < 0.12 && abs(velW) < 1.0
            let settledH = abs(bodyH - targetH) < 0.12 && abs(velH) < 1.0
            let glossMoving = glossT >= 0
            finished = settledW && settledH && !glossMoving && !rollMoving
        }

        // 飞溅液滴
        var splashesAlive = false
        var i = splashState.count - 1
        while i >= 0 {
            splashState[i].life += Double(dt)
            if splashState[i].life >= splashState[i].maxLife {
                splashState.remove(at: i)
            } else {
                splashesAlive = true
                splashState[i].vy += 1500 * dt
                splashState[i].x += splashState[i].vx * dt
                splashState[i].y += splashState[i].vy * dt
            }
            i -= 1
        }

        // 卡扣亮线
        var flashMoving = false
        if flashT >= 0 {
            flashT += Double(dt)
            let fa = clamp(CGFloat(1 - flashT / 0.3), 0, 1)
            snap.flashOpacity = fa * 0.9
            if flashT < 0.3 { flashMoving = true } else { flashT = -1; snap.flashOpacity = 0 }
        }

        // 史莱姆底部粘液滴
        var dripsMoving = false
        if animStyle == .slime && !animFast {
            let bw = bodyW * scaleX
            let bh = max(2, bodyH * scaleY)
            for idx in dripState.indices {
                let r = dripState[idx].radius
                let restY = bh - r * 0.95
                let dk = dripState[idx].k
                let dz = max(0.08, min(0.65, 0.53 * dripState[idx].zetaMul))
                let dc = 2 * sqrt(dk) * dz
                let a = -dk * (dripState[idx].y - restY) - dc * dripState[idx].vy
                dripState[idx].vy += a * dt
                dripState[idx].y += dripState[idx].vy * dt
                let maxDrop = bh + r * 2.4
                if dripState[idx].y > maxDrop { dripState[idx].y = maxDrop; dripState[idx].vy *= -0.15 }
                let minY = bh - r * 1.6
                if dripState[idx].y < minY { dripState[idx].y = minY; dripState[idx].vy *= 0.4 }
                let cx = bodyW / 2 + dripState[idx].frac * bodyW * scaleX
                snap.drips.append(NotchShelfDrip(x: cx, y: dripState[idx].y * scaleY, radius: r))
                if abs(dripState[idx].vy) > 3 || abs(dripState[idx].y - restY) > 0.6 { dripsMoving = true }
            }
            _ = bw
        }
        snap.splashes = splashState.map { NotchShelfSplash(x: $0.x, y: $0.y, radius: $0.radius * CGFloat(1 - $0.life / $0.maxLife)) }

        snap.bodyWidth = bodyW
        snap.bodyHeight = bodyH

        // 更新窗口尺寸（顶部固定，史莱姆模式底部留透明余量放小液团）
        let wf = windowFrame(width: bodyW, height: bodyH, layout: layout, style: animStyle)
        panel.setFrame(wf, display: true)
        visualPanelFrame = visualFrame(width: bodyW, height: bodyH, layout: layout)
        anim = snap

        let allSettled = finished && !splashesAlive && !flashMoving && !dripsMoving
        if allSettled {
            finishAnimation(layout: layout, panel: panel)
        }
    }

    private func stepSpring(_ x: inout CGFloat, _ v: inout CGFloat, _ target: CGFloat, _ k: CGFloat, _ c: CGFloat, _ dt: CGFloat) {
        let a = -k * (x - target) - c * v
        let nv = v + a * dt
        x += nv * dt
        v = nv
    }

    private func finishAnimation(layout: NotchLayout, panel: NSWindow) {
        isAnimating = false
        stopAnimTimer()
        if animOpening {
            let W1 = expandedWidth(layout), H1 = expandedHeight(layout)
            bodyW = W1
            bodyH = H1
            velW = 0
            velH = 0
            let wf = windowFrame(width: W1, height: H1, layout: layout, style: animStyle)
            panel.setFrame(wf, display: true)
            visualPanelFrame = visualFrame(width: W1, height: H1, layout: layout)
            anim = NotchShelfAnimSnapshot(
                bodyWidth: W1,
                bodyHeight: H1,
                cornerRadius: 22,
                contentAlpha: 1,
                contentOffsetY: 0,
                contentScaleX: 1,
                contentScaleY: 1
            )
        } else {
            let W0 = layout.notchRect.width, H0 = layout.notchRect.height
            bodyW = W0
            bodyH = H0
            velW = 0
            velH = 0
            panel.setFrame(collapsedFrame(layout), display: true)
            visualPanelFrame = collapsedFrame(layout)
            anim = NotchShelfAnimSnapshot(bodyWidth: W0, bodyHeight: H0, cornerRadius: 8)
        }
        splashState.removeAll()
        dripState.removeAll()
        glossT = -1
        flashT = -1
        snapScriptActive = false
    }

    private var isMouseInsidePanel: Bool {
        guard panel != nil else { return false }
        return visualPanelFrame.contains(NSEvent.mouseLocation)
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
            if !visualPanelFrame.contains(point) {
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
            // 落文件后按当前动效轻轻“砸”一下（史莱姆会溅出粘液滴）
            applyDropKick()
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

    /// 清除一组卡片：只移除暂存架记录，绝不动源文件
    func clearItems(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        store.remove(ids: ids)
        selectedIDs.subtract(ids)
        if let focusedID, ids.contains(focusedID) { self.focusedID = selectedIDs.first }
        store.refreshAvailability()
    }

    func prepareContextMenu(itemID: UUID) {
        if !selectedIDs.contains(itemID) {
            selectedIDs = [itemID]
            focusedID = itemID
        }
    }

    /// 删除下载来源卡片的源文件：移到废纸篓，再移除卡片；手动拖入的文件不允许走这里
    func deleteSourceFiles(_ ids: Set<UUID>) {
        var removed = 0
        var failed = 0
        for id in ids {
            guard let item = store.items.first(where: { $0.id == id }) else { continue }
            guard item.isFromDownloads else { continue }
            guard let path = store.filePath(for: item) else {
                store.remove(id)
                selectedIDs.remove(id)
                continue
            }
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path) {
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    removed += 1
                } catch {
                    failed += 1
                    NotchDebugLog.shared.log("trash failed for \(url.lastPathComponent): \(error.localizedDescription)")
                    continue
                }
            }
            store.remove(id)
            selectedIDs.remove(id)
            if focusedID == id { focusedID = selectedIDs.first }
        }
        store.refreshAvailability()
        if failed > 0 {
            showMessage("有 \(failed) 个文件移到废纸篓失败，已保留卡片")
        } else if removed > 0 {
            showMessage("已删除 \(removed) 个源文件（移到废纸篓）")
        }
    }

    func selectFromMarquee(ids: Set<UUID>, additive: Bool) {
        if additive {
            selectedIDs.formUnion(ids)
        } else {
            selectedIDs = ids
        }
        focusedID = selectedIDs.first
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