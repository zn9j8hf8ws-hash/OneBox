import AppKit
import SwiftUI

struct DragMenuEntry {
    let title: String
    let isSeparator: Bool
    let isDestructive: Bool
    let action: (() -> Void)?

    init(title: String, isDestructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isSeparator = false
        self.isDestructive = isDestructive
        self.action = action
    }

    private init(separator: Bool) {
        self.title = ""
        self.isSeparator = separator
        self.isDestructive = false
        self.action = nil
    }

    static var separator: DragMenuEntry {
        DragMenuEntry(separator: true)
    }
}

struct FileDragSurface: NSViewRepresentable {
    let fileURLs: [URL]
    let menuEntries: [DragMenuEntry]
    let onClick: () -> Void
    let onHover: (Bool) -> Void
    let onSuccess: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = DragView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? DragView else { return }
        update(view)
    }

    private func update(_ view: DragView) {
        view.fileURLs = fileURLs
        view.menuEntries = menuEntries
        view.onClick = onClick
        view.onHover = onHover
        view.onSuccess = onSuccess
    }

    private final class DragView: NSView, NSDraggingSource {
        var fileURLs: [URL] = []
        var menuEntries: [DragMenuEntry] = []
        var onClick: (() -> Void)?
        var onHover: ((Bool) -> Void)?
        var onSuccess: (() -> Void)?

        private var didDrag = false
        private var trackingAreaReference: NSTrackingArea?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func updateTrackingAreas() {
            if let trackingAreaReference {
                removeTrackingArea(trackingAreaReference)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self
            )
            addTrackingArea(area)
            trackingAreaReference = area
            super.updateTrackingAreas()
        }

        override func mouseEntered(with event: NSEvent) {
            onHover?(true)
        }

        override func mouseExited(with event: NSEvent) {
            onHover?(false)
        }

        override func mouseDown(with event: NSEvent) {
            didDrag = false
        }

        override func mouseUp(with event: NSEvent) {
            if !didDrag {
                onClick?()
            }
            didDrag = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard !didDrag, !fileURLs.isEmpty else { return }
            didDrag = true

            let iconSize = NSSize(width: 48, height: 48)
            let base = NSPoint(
                x: (bounds.width - iconSize.width) / 2,
                y: (bounds.height - iconSize.height) / 2
            )
            let draggingItems = fileURLs.enumerated().map { index, url -> NSDraggingItem in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = iconSize
                let offset = CGFloat(index) * 3
                item.setDraggingFrame(
                    NSRect(
                        x: base.x + offset,
                        y: base.y + offset,
                        width: iconSize.width,
                        height: iconSize.height
                    ),
                    contents: icon
                )
                return item
            }
            beginDraggingSession(with: draggingItems, event: event, source: self)
                .animatesToStartingPositionsOnCancelOrFail = true
        }

        override func rightMouseDown(with event: NSEvent) {
            guard !menuEntries.isEmpty else {
                super.rightMouseDown(with: event)
                return
            }
            let menu = NSMenu()
            for (index, entry) in menuEntries.enumerated() {
                if entry.isSeparator {
                    menu.addItem(.separator())
                    continue
                }
                let item = NSMenuItem(
                    title: entry.title,
                    action: #selector(performMenuAction(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = index
                if entry.isDestructive {
                    item.attributedTitle = NSAttributedString(
                        string: entry.title,
                        attributes: [.foregroundColor: NSColor.systemRed]
                    )
                }
                menu.addItem(item)
            }
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }

        override func scrollWheel(with event: NSEvent) {
            super.scrollWheel(with: event)
        }

        @objc private func performMenuAction(_ sender: NSMenuItem) {
            guard let index = sender.representedObject as? Int,
                  menuEntries.indices.contains(index) else { return }
            menuEntries[index].action?()
        }

        func draggingSession(
            _ session: NSDraggingSession,
            sourceOperationMaskFor context: NSDraggingContext
        ) -> NSDragOperation {
            .copy
        }

        func draggingSession(
            _ session: NSDraggingSession,
            endedAt screenPoint: NSPoint,
            operation: NSDragOperation
        ) {
            guard operation != [] else { return }
            DispatchQueue.main.async { [weak self] in self?.onSuccess?() }
        }
    }
}
