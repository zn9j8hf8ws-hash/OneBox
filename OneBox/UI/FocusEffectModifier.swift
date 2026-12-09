import AppKit
import Combine
import SwiftUI

@MainActor
final class ModifierKeyMonitor: ObservableObject {
    static let shared = ModifierKeyMonitor()

    @Published private(set) var commandPressed = false
    private var monitor: Any?

    private init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.commandPressed = event.modifierFlags.contains(.command)
            return event
        }
    }
}

@MainActor
final class ScrollActivityTracker: ObservableObject {
    @Published private(set) var isScrolling = false

    private var lastActivity = Date.distantPast
    private var endTask: Task<Void, Never>?

    func touch() {
        lastActivity = Date()
        if !isScrolling {
            isScrolling = true
        }
        guard endTask == nil else { return }
        endTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard Date().timeIntervalSince(self.lastActivity) >= 0.14 else { continue }
                self.isScrolling = false
                self.endTask = nil
                return
            }
        }
    }

    func stop() {
        endTask?.cancel()
        endTask = nil
        isScrolling = false
    }
}

struct ScrollViewConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(from: view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(from: nsView) }
    }

    private func configure(from view: NSView, attempt: Int = 0) {
        var candidate: NSView? = view
        while let current = candidate {
            if let scrollView = current as? NSScrollView {
                scrollView.drawsBackground = false
                scrollView.backgroundColor = .clear
                scrollView.contentView.drawsBackground = false
                scrollView.contentView.backgroundColor = .clear
                scrollView.scrollerStyle = .overlay
                scrollView.scrollerKnobStyle = .dark
                scrollView.autohidesScrollers = true
                scrollView.verticalScroller?.controlSize = .small
                scrollView.verticalScroller?.alphaValue = 0.78
                return
            }
            candidate = current.superview
        }
        guard attempt < 8 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            configure(from: view, attempt: attempt + 1)
        }
    }
}

private struct DisableFocusEffectsModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.focusEffectDisabled()
        } else {
            content
        }
    }
}

extension View {
    func disableFocusEffects() -> some View {
        modifier(DisableFocusEffectsModifier())
    }
}
