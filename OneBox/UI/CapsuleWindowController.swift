import AppKit
import QuartzCore
import SwiftUI

final class CapsuleWindowController {
    private let panel: KeyablePanel
    private var hideWorkItem: DispatchWorkItem?
    private var generation: UInt64 = 0
    private let width: CGFloat = 340
    private let height: CGFloat = 84

    init() {
        panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
    }

    func show(_ payload: CapsulePayload, duration: TimeInterval) {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        generation &+= 1
        let currentGeneration = generation

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.wantsLayer = true

        let host = NSHostingView(rootView: CapsuleView(payload: payload))
        host.frame = NSRect(
            x: (width - 288) / 2,
            y: (height - 52) / 2,
            width: 288,
            height: 52
        )
        host.wantsLayer = true
        container.addSubview(host)
        panel.contentView = container

        positionOnMouseScreen()
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        addJellyAnimation(to: host.layer)

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == currentGeneration else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.30
                self.panel.animator().alphaValue = 0
            } completionHandler: {
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func positionOnMouseScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(
            x: visible.midX - width / 2,
            y: visible.maxY - height
        ))
    }

    private func addJellyAnimation(to layer: CALayer?) {
        guard let layer else { return }
        layer.removeAnimation(forKey: "onebox.jelly.x")
        layer.removeAnimation(forKey: "onebox.jelly.y")

        let times: [NSNumber] = [0, 0.18, 0.34, 0.50, 0.66, 0.80, 0.92, 1]
        let x = CAKeyframeAnimation(keyPath: "transform.scale.x")
        x.values = [0.72, 1.14, 0.90, 1.06, 0.97, 1.025, 0.992, 1.0]
        x.keyTimes = times
        x.duration = 0.72
        x.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let y = CAKeyframeAnimation(keyPath: "transform.scale.y")
        y.values = [0.88, 0.90, 1.12, 0.96, 1.035, 0.985, 1.006, 1.0]
        y.keyTimes = times
        y.duration = 0.72
        y.timingFunction = CAMediaTimingFunction(name: .easeOut)

        layer.add(x, forKey: "onebox.jelly.x")
        layer.add(y, forKey: "onebox.jelly.y")
    }
}
