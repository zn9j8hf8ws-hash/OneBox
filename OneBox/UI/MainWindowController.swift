import AppKit
import QuickLookUI
import SwiftUI

final class MainWindowController: NSWindowController, NSWindowDelegate {
    let panel: KeyablePanel
    let viewModel: HistoryViewModel
    var onHide: (() -> Void)?
    var quickLookController: QuickLookController?

    private var keyMonitor: Any?
    private var hoverObserver: NSObjectProtocol?
    private var autoHideWorkItem: DispatchWorkItem?
    private let onSettings: () -> Void

    init(viewModel: HistoryViewModel, onSettings: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onSettings = onSettings

        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 372, height: 600),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = Self.windowLevel()
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.minSize = NSSize(width: 320, height: 420)
        panel.animationBehavior = .none
        panel.title = "OneBox"

        let root = HistoryView(viewModel: viewModel, onSettings: onSettings)
        panel.contentView = NSHostingView(rootView: root)
        panel.setFrameAutosaveName("OneBox.MainWindow")
        if !panel.setFrameUsingName("OneBox.MainWindow") {
            Self.centerOnMouseScreen(panel)
        }

        self.panel = panel
        super.init(window: panel)
        panel.nextResponder = self
        panel.delegate = self
        installKeyboardMonitor()
        hoverObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxHoverChanged,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            guard UserDefaults.standard.bool(forKey: "autoFadeOnHover") else {
                self.panel.alphaValue = 1
                return
            }
            let hovering = notification.object as? Bool ?? true
            self.panel.alphaValue = hovering ? 1 : UserDefaults.standard.double(forKey: "idleOpacity")
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let hoverObserver {
            NotificationCenter.default.removeObserver(hoverObserver)
        }
        autoHideWorkItem?.cancel()
    }

    func show() {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
        panel.alphaValue = 1
        viewModel.open()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hide(restoreFocus: Bool = true) {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
        panel.saveFrame(usingName: "OneBox.MainWindow")
        panel.orderOut(nil)
        if restoreFocus {
            onHide?()
        }
    }

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func setPinned(_ pinned: Bool) {
        applyWindowLevel()
    }

    func applyWindowLevel() {
        panel.level = Self.windowLevel()
    }

    func windowDidResignKey(_ notification: Notification) {
        scheduleAutoHide()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = quickLookController
        panel.delegate = quickLookController
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {}

    private func installKeyboardMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }

            if event.keyCode == 53 {
                let result = EscapeHandlingResult()
                NotificationCenter.default.post(name: .oneBoxEscapeRequested, object: result)
                if !result.handled {
                    self.hide()
                }
                return nil
            }

            let isEditing = self.panel.firstResponder is NSTextView
            if isEditing {
                if event.keyCode == 36 || event.keyCode == 76 {
                    self.viewModel.activateSelected(plainText: event.modifierFlags.contains(.option))
                    return nil
                }
                return event
            }

            let characters = event.charactersIgnoringModifiers?.lowercased()
            let commandOnly = event.modifierFlags.contains(.command)
                && !event.modifierFlags.contains(.shift)
                && !event.modifierFlags.contains(.option)
                && !event.modifierFlags.contains(.control)
            if commandOnly, characters == "q" {
                NSApp.terminate(nil)
                return nil
            }
            if commandOnly, characters == "w" || characters == "m" {
                self.hide()
                return nil
            }
            if commandOnly, characters == "," {
                NotificationCenter.default.post(name: .oneBoxOpenSettings, object: nil)
                return nil
            }
            if commandOnly, characters == "f" {
                NotificationCenter.default.post(name: .oneBoxFocusSearch, object: nil)
                return nil
            }
            if commandOnly, characters == "h" {
                NSApp.hide(nil)
                return nil
            }
            if event.modifierFlags.contains([.command, .shift]),
               event.keyCode == 51 || event.keyCode == 117 {
                NotificationCenter.default.post(name: .oneBoxDeleteSelectedDownloadFiles, object: nil)
                return nil
            }
            if event.modifierFlags.contains(.command), characters == "a" {
                self.viewModel.selectAllInCurrentMode()
                return nil
            }
            if event.modifierFlags.contains(.command), characters == "c" {
                self.viewModel.copySelection()
                return nil
            }
            if event.keyCode == 49 {
                self.viewModel.previewSelectedDownloads()
                return nil
            }

            switch event.keyCode {
            case 125:
                self.viewModel.moveSelection(by: 1)
                return nil
            case 126:
                self.viewModel.moveSelection(by: -1)
                return nil
            case 36, 76:
                self.viewModel.activateSelected(plainText: event.modifierFlags.contains(.option))
                return nil
            case 51, 117:
                self.viewModel.deleteSelected()
                return nil
            default:
                return event
            }
        }
    }

    private static func centerOnMouseScreen(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let size = panel.frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2
        )
        panel.setFrameOrigin(origin)
    }

    private static func windowLevel() -> NSWindow.Level {
        let pinned = UserDefaults.standard.object(forKey: "windowPinned") as? Bool ?? false
        guard pinned else { return .normal }
        let aboveFullScreen = UserDefaults.standard.bool(forKey: "windowAboveFullScreen")
        return aboveFullScreen ? .screenSaver : .floating
    }

    private func scheduleAutoHide() {
        guard !Self.isWindowPinned else { return }
        autoHideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.performAutoHideIfNeeded()
        }
        autoHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func performAutoHideIfNeeded() {
        guard panel.isVisible, !panel.isKeyWindow else { return }
        guard !NSApp.isActive else { return }
        guard !Self.isWindowPinned else { return }
        guard panel.attachedSheet == nil else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(),
           let preview = QLPreviewPanel.shared(),
           preview.isVisible {
            return
        }
        hide(restoreFocus: false)
    }

    private static var isWindowPinned: Bool {
        UserDefaults.standard.object(forKey: "windowPinned") as? Bool ?? false
    }
}
