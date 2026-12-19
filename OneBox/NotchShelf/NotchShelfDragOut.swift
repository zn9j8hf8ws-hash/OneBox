import AppKit
import SwiftUI

/// 卡片上的鼠标区域：不拖动就当作点击（打开 / ⌘点击多选），拖动就发起原生拖出会话。
struct NotchShelfCardMouseArea: NSViewRepresentable {
    let itemID: UUID
    let controller: NotchShelfController

    func makeNSView(context: Context) -> NotchCardDragView {
        let view = NotchCardDragView()
        view.itemID = itemID
        view.controller = controller
        return view
    }

    func updateNSView(_ nsView: NotchCardDragView, context: Context) {
        nsView.itemID = itemID
        nsView.controller = controller
    }
}

final class NotchCardDragView: NSView, NSDraggingSource {
    weak var controller: NotchShelfController?
    var itemID: UUID?

    private var downPoint: NSPoint?
    private var dragStarted = false

    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downPoint = event.locationInWindow
        dragStarted = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragStarted, let down = downPoint, let controller, let itemID else { return }
        let now = event.locationInWindow
        guard hypot(now.x - down.x, now.y - down.y) >= 4 else { return }
        guard let draggingItems = controller.makeDraggingItems(for: itemID, anchorView: self),
              !draggingItems.isEmpty else { return }
        dragStarted = true
        controller.dragOutDidBegin(itemCount: draggingItems.count)
        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            downPoint = nil
            dragStarted = false
        }
        guard let down = downPoint, !dragStarted else { return }
        guard hypot(event.locationInWindow.x - down.x, event.locationInWindow.y - down.y) < 4 else { return }
        controller?.handleCardClick(itemID: itemID, command: event.modifierFlags.contains(.command))
    }

    // MARK: - NSDraggingSource：只允许复制

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool {
        // 按住 ⌘/⌥ 也不能把“复制”改成“移动”
        true
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        controller?.dragOutDidEnd(operation: operation)
    }
}

/// 把暂存卡片组装成拖出用的 NSDraggingItem 和 pasteboard 内容。
enum NotchDragPayload {
    @MainActor
    static func draggingItems(
        for items: [NotchShelfItem],
        store: NotchShelfStore,
        anchorView: NSView
    ) -> [NSDraggingItem] {
        let anchor = NSRect(x: anchorView.bounds.midX - 20, y: anchorView.bounds.midY - 20, width: 40, height: 40)
        var result: [NSDraggingItem] = []
        for (offset, item) in items.enumerated() {
            guard let writer = pasteboardWriter(for: item, store: store) else { continue }
            let draggingItem = NSDraggingItem(pasteboardWriter: writer)
            let frame = anchor.offsetBy(dx: CGFloat(offset) * 10, dy: -CGFloat(offset) * 10)
            draggingItem.setDraggingFrame(frame, contents: previewImage(for: item, store: store))
            result.append(draggingItem)
        }
        return result
    }

    @MainActor
    static func pasteboardWriter(for item: NotchShelfItem, store: NotchShelfStore) -> NSPasteboardItem? {
        let pb = NSPasteboardItem()
        // 私有标记：拖回自己暂存架时识别，不重复接收
        pb.setString("1", forType: NotchDropTypes.internalMarker)

        switch item.kind {
        case .file:
            guard let path = store.filePath(for: item) else { return nil }
            appendFile(path: path, to: pb)

        case .image:
            guard let url = store.storedURL(for: item) else { return nil }
            appendFile(path: url.path, to: pb)
            if let data = try? Data(contentsOf: url) {
                if let rep = NSBitmapImageRep(data: data) {
                    if let png = rep.representation(using: .png, properties: [:]) {
                        pb.setData(png, forType: .png)
                    }
                    if let tiff = rep.representation(using: .tiff, properties: [:]) {
                        pb.setData(tiff, forType: .tiff)
                    }
                }
            }

        case .text:
            guard let text = item.text else { return nil }
            pb.setString(text, forType: .string)

        case .link:
            guard let string = item.urlString else { return nil }
            pb.setString(string, forType: NotchDropTypes.url)
            pb.setString(string, forType: .string)
            pb.setString(item.title, forType: NSPasteboard.PasteboardType("public.url-name"))
        }
        return pb
    }

    /// 文件和图片都通过本地文件 URL 交给目标应用（Finder、微信、邮件、浏览器上传区都认）。
    private static func appendFile(path: String, to pb: NSPasteboardItem) {
        let url = URL(fileURLWithPath: path)
        pb.setString(url.absoluteString, forType: .fileURL)
        // Chromium 系浏览器上传区还会读旧的文件名列表
        pb.setPropertyList([path], forType: NSPasteboard.PasteboardType("NSFilenamesPboardType"))
    }

    @MainActor
    private static func previewImage(for item: NotchShelfItem, store: NotchShelfStore) -> NSImage {
        switch item.kind {
        case .file:
            if let path = store.filePath(for: item) {
                return NSWorkspace.shared.icon(forFile: path)
            }
        case .image:
            if let url = store.storedURL(for: item), let image = NSImage(contentsOf: url) {
                return image
            }
        case .text:
            if let symbol = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil) {
                return symbol
            }
        case .link:
            if let symbol = NSImage(systemSymbolName: "link", accessibilityDescription: nil) {
                return symbol
            }
        }
        return NSImage(size: NSSize(width: 40, height: 40))
    }
}