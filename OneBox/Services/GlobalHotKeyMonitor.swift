import AppKit
import ApplicationServices

final class GlobalHotKeyMonitor {
    private var monitor: Any?
    private var spec: HotKeySpec?
    private var handler: (() -> Void)?

    var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    func start(spec: HotKeySpec, handler: @escaping () -> Void) {
        stop()
        guard AXIsProcessTrusted() else { return }
        self.spec = spec
        self.handler = handler
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let spec = self.spec else { return }
            guard UInt32(event.keyCode) == spec.keyCode,
                  HotKeySpec.modifiers(from: event.modifierFlags) == spec.modifiers else {
                return
            }
            DispatchQueue.main.async {
                self.handler?()
            }
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        spec = nil
        handler = nil
    }

    deinit {
        stop()
    }
}
