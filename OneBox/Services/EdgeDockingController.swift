import AppKit

final class EdgeDockingController {
    private enum Edge {
        case left, right, top, bottom
    }

    private weak var panel: NSPanel?
    private var timer: Timer?
    private var dockedEdge: Edge?
    private var restoreFrame: NSRect?

    var isDocked: Bool { dockedEdge != nil }

    init(panel: NSPanel) {
        self.panel = panel
    }

    func start() {
        stop()
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.tick()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func restoreIfDocked() {
        guard dockedEdge != nil else { return }
        restore(animated: false)
    }

    private func tick() {
        guard let panel else { return }
        guard UserDefaults.standard.bool(forKey: "edgeDocking") else {
            restoreIfDocked()
            return
        }
        guard panel.isVisible else { return }

        let mouse = NSEvent.mouseLocation
        if let edge = dockedEdge, let screen = screen(for: panel.frame) {
            if edgeHitRect(edge, panel: panel, screen: screen).contains(mouse) {
                restore(animated: true)
            }
            return
        }

        guard !panel.frame.contains(mouse), !panel.isKeyWindow else { return }
        guard let screen = screen(for: panel.frame), let edge = nearestEdge(for: panel.frame, screen: screen) else {
            return
        }
        dock(edge, panel: panel, screen: screen)
    }

    private func dock(_ edge: Edge, panel: NSPanel, screen: NSScreen) {
        restoreFrame = panel.frame
        dockedEdge = edge
        var frame = panel.frame
        let visible = screen.visibleFrame
        switch edge {
        case .left:
            frame.origin.x = visible.minX - frame.width + 6
        case .right:
            frame.origin.x = visible.maxX - 6
        case .top:
            frame.origin.y = visible.maxY - 6
        case .bottom:
            frame.origin.y = visible.minY - frame.height + 6
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().setFrame(frame, display: true)
        }
    }

    private func restore(animated: Bool) {
        guard let panel, let restoreFrame else {
            dockedEdge = nil
            self.restoreFrame = nil
            return
        }
        dockedEdge = nil
        self.restoreFrame = nil
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().setFrame(restoreFrame, display: true)
            }
        } else {
            panel.setFrame(restoreFrame, display: true)
        }
    }

    private func nearestEdge(for frame: NSRect, screen: NSScreen) -> Edge? {
        let visible = screen.visibleFrame
        let threshold: CGFloat = 10
        let candidates: [(Edge, CGFloat)] = [
            (.left, abs(frame.minX - visible.minX)),
            (.right, abs(visible.maxX - frame.maxX)),
            (.top, abs(visible.maxY - frame.maxY)),
            (.bottom, abs(frame.minY - visible.minY))
        ]
        return candidates
            .filter { $0.1 <= threshold }
            .min(by: { $0.1 < $1.1 })?
            .0
    }

    private func edgeHitRect(_ edge: Edge, panel: NSPanel, screen: NSScreen) -> NSRect {
        let frame = panel.frame
        let visible = screen.visibleFrame
        switch edge {
        case .left:
            return NSRect(x: visible.minX, y: frame.minY, width: 16, height: frame.height)
        case .right:
            return NSRect(x: visible.maxX - 16, y: frame.minY, width: 16, height: frame.height)
        case .top:
            return NSRect(x: frame.minX, y: visible.maxY - 16, width: frame.width, height: 16)
        case .bottom:
            return NSRect(x: frame.minX, y: visible.minY, width: frame.width, height: 16)
        }
    }

    private func screen(for frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { left, right in
            left.frame.intersection(frame).area < right.frame.intersection(frame).area
        }
    }
}

private extension NSRect {
    var area: CGFloat {
        guard !isNull, !isEmpty else { return 0 }
        return width * height
    }
}
