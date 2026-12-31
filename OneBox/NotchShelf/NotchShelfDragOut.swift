import AppKit
import UniformTypeIdentifiers
import ImageIO
import SwiftUI

/// 暂存架里的图标格子：整格是一个原生 NSView，自己画图标 / 文件名 / 来源 App 角标，
/// 自己处理点击 / 右键菜单 / 拖动拖出，不走 SwiftUI 手势，避免拖拽被上层视图吃掉。
struct NotchIconCell: NSViewRepresentable {
    let item: NotchShelfItem
    let image: NSImage
    let badgeImage: NSImage?
    let title: String
    let isSelected: Bool
    let toneDark: Bool
    let animationStyle: NotchShelfAnimationStyle
    let controller: NotchShelfController

    func makeNSView(context: Context) -> NotchIconCellView {
        let view = NotchIconCellView()
        view.configure(
            item: item,
            image: image,
            badgeImage: badgeImage,
            title: title,
            isSelected: isSelected,
            toneDark: toneDark,
            animationStyle: animationStyle,
            controller: controller
        )
        return view
    }

    func updateNSView(_ nsView: NotchIconCellView, context: Context) {
        nsView.configure(
            item: item,
            image: image,
            badgeImage: badgeImage,
            title: title,
            isSelected: isSelected,
            toneDark: toneDark,
            animationStyle: animationStyle,
            controller: controller
        )
    }
}

final class NotchIconCellView: NSView, NSDraggingSource {
    private var item: NotchShelfItem?
    private var iconImage: NSImage?
    private var badgeImage: NSImage?
    private var titleText: String = ""
    private var isSelectedCell = false
    private var toneDark = true
    private var popStyle: NotchShelfAnimationStyle = .slime
    private var lastAnimatedID: UUID?
    private weak var controller: NotchShelfController?

    private var hovered = false
    private var tracking: NSTrackingArea?
    private var downPoint: NSPoint?
    private var dragStarted = false

    /// 格子 60×80：上面 52 高的图标位，下面一行小文件名
    private let iconSide: CGFloat = 52
    private let titleHeight: CGFloat = 18

    func configure(
        item: NotchShelfItem,
        image: NSImage,
        badgeImage: NSImage?,
        title: String,
        isSelected: Bool,
        toneDark: Bool,
        animationStyle: NotchShelfAnimationStyle,
        controller: NotchShelfController
    ) {
        let needsRedraw = self.item?.id != item.id
            || self.isSelectedCell != isSelected
            || self.toneDark != toneDark
            || self.badgeImage !== badgeImage
            || self.titleText != title
            || self.iconImage !== image
        self.item = item
        self.iconImage = image
        self.badgeImage = badgeImage
        self.titleText = title
        self.isSelectedCell = isSelected
        self.toneDark = toneDark
        self.popStyle = animationStyle
        self.controller = controller
        self.toolTip = item.title
        if needsRedraw { needsDisplay = true }
        playPopIfNeeded()
    }

    override var acceptsFirstResponder: Bool { false }

    /// 坐标系改成左上原点：图标在上（y 小）、文件名在下
    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 只在「本 App 自己正在按/拖/右键这个格子」时才接管命中；
    /// 外部应用往里拖文件时返回 nil，让命中落到宿主视图当拖放目标。
    private static var trackingOwnMouse = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent else { return nil }
        switch event.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp:
            return super.hitTest(point)
        case .leftMouseDragged where Self.trackingOwnMouse:
            return super.hitTest(point)
        default:
            return nil
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let iconX = (bounds.width - iconSide) / 2
        let iconRect = NSRect(x: iconX, y: 2, width: iconSide, height: iconSide)
        let path = CGPath(roundedRect: iconRect, cornerWidth: 13, cornerHeight: 13, transform: nil)

        let ink = toneDark ? NSColor.white : BackdropTone.inkDark

        // 底板
        if isSelectedCell {
            context.addPath(path)
            context.setFillColor(ink.withAlphaComponent(toneDark ? 0.22 : 0.14).cgColor)
            context.fillPath()
            context.addPath(path)
            context.setStrokeColor(ink.withAlphaComponent(toneDark ? 0.7 : 0.5).cgColor)
            context.setLineWidth(1.2)
            context.strokePath()
        } else if hovered {
            context.addPath(path)
            context.setFillColor(ink.withAlphaComponent(toneDark ? 0.10 : 0.08).cgColor)
            context.fillPath()
        }

        // 图标
        if let iconImage {
            let target = iconRect.insetBy(dx: 8, dy: 8)
            let size = iconImage.size
            if size.width > 0, size.height > 0 {
                let scale = min(target.width / size.width, target.height / size.height)
                let drawSize = NSSize(width: size.width * scale, height: size.height * scale)
                let drawRect = NSRect(
                    x: target.midX - drawSize.width / 2,
                    y: target.midY - drawSize.height / 2,
                    width: drawSize.width,
                    height: drawSize.height
                )
                iconImage.draw(
                    in: drawRect,
                    from: .zero,
                    operation: .sourceOver,
                    fraction: item?.unavailable == true ? 0.35 : 1.0,
                    respectFlipped: true,
                    hints: [.interpolation: NSImageInterpolation.high]
                )
            }
        }

        // 来源 App 小图标（右下角）
        if let badgeImage {
            let badgeSide: CGFloat = 16
            let badgeRect = NSRect(
                x: iconRect.maxX - badgeSide - 2,
                y: iconRect.maxY - badgeSide - 2,
                width: badgeSide,
                height: badgeSide
            )
            // 小圆底：浅底时用浅色衬托，避免深色徽章糊在深底上
            let disc = NSRect(x: badgeRect.minX - 1.5, y: badgeRect.minY - 1.5, width: badgeSide + 3, height: badgeSide + 3)
            context.setFillColor((toneDark ? NSColor.black : NSColor.white).withAlphaComponent(0.65).cgColor)
            context.fillEllipse(in: disc)
            badgeImage.draw(
                in: badgeRect,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0,
                respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.high]
            )
        }

        // 文件名（常显一行）
        let titleRect = NSRect(x: 2, y: bounds.height - titleHeight - 1, width: bounds.width - 4, height: titleHeight)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .regular),
            .foregroundColor: ink.withAlphaComponent(toneDark ? 0.88 : 0.85),
            .paragraphStyle: paragraph
        ]
        (titleText as NSString).draw(in: titleRect, withAttributes: attrs)
    }

    // MARK: - 弹入动效

    /// 新拖入的卡片（createdAt 很新）按当前动效样式弹出来一次
    private func playPopIfNeeded() {
        guard let item else { return }
        guard lastAnimatedID != item.id else { return }
        let age = Date().timeIntervalSince(item.createdAt)
        guard age >= 0, age < 1.2 else {
            lastAnimatedID = item.id
            return
        }
        lastAnimatedID = item.id
        wantsLayer = true
        guard let layer else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch popStyle {
        case .slime:
            addKeyframe(to: layer, keyPath: "transform.scale",
                        values: [0.10, 1.42, 0.78, 1.20, 0.92, 1.05, 1.0],
                        keyTimes: [0, 0.26, 0.45, 0.62, 0.78, 0.90, 1.0], duration: 0.78)
            addKeyframe(to: layer, keyPath: "transform.translation.y",
                        values: [20, -7, 4, -3, 1, 0, 0],
                        keyTimes: [0, 0.26, 0.45, 0.62, 0.78, 0.90, 1.0], duration: 0.78)
            addKeyframe(to: layer, keyPath: "opacity",
                        values: [0, 1, 1, 1, 1, 1, 1],
                        keyTimes: [0, 0.26, 0.45, 0.62, 0.78, 0.90, 1.0], duration: 0.78)
        case .squeeze:
            addKeyframe(to: layer, keyPath: "transform.scale.y",
                        values: [0.72, 1.06, 1.0], keyTimes: [0, 0.55, 1.0], duration: 0.50)
            addKeyframe(to: layer, keyPath: "transform.scale.x",
                        values: [1.12, 0.97, 1.0], keyTimes: [0, 0.55, 1.0], duration: 0.50)
            addKeyframe(to: layer, keyPath: "opacity",
                        values: [0, 1, 1], keyTimes: [0, 0.4, 1.0], duration: 0.50)
        case .unroll:
            addKeyframe(to: layer, keyPath: "transform.translation.y",
                        values: [-20, 0], keyTimes: [0, 1.0], duration: 0.50)
            addKeyframe(to: layer, keyPath: "transform.scale.y",
                        values: [0.86, 1.0], keyTimes: [0, 1.0], duration: 0.50)
            addKeyframe(to: layer, keyPath: "opacity",
                        values: [0, 1], keyTimes: [0, 1.0], duration: 0.50)
        case .ink:
            addKeyframe(to: layer, keyPath: "transform.scale",
                        values: [0.86, 1.0], keyTimes: [0, 1.0], duration: 0.55)
            addKeyframe(to: layer, keyPath: "opacity",
                        values: [0, 1], keyTimes: [0, 1.0], duration: 0.55)
        case .snap:
            addKeyframe(to: layer, keyPath: "transform.scale",
                        values: [0.88, 1.04, 1.0], keyTimes: [0, 0.65, 1.0], duration: 0.34)
            addKeyframe(to: layer, keyPath: "transform.translation.y",
                        values: [-10, 1, 0], keyTimes: [0, 0.65, 1.0], duration: 0.34)
            addKeyframe(to: layer, keyPath: "opacity",
                        values: [0, 1, 1], keyTimes: [0, 0.4, 1.0], duration: 0.34)
        }
        CATransaction.commit()
    }

    private func addKeyframe(to layer: CALayer, keyPath: String, values: [CGFloat], keyTimes: [NSNumber], duration: Double) {
        let anim = CAKeyframeAnimation(keyPath: keyPath)
        anim.values = values.map { NSNumber(value: Double($0)) }
        anim.keyTimes = keyTimes
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        anim.fillMode = .backwards
        layer.add(anim, forKey: "pop.\(keyPath)")
    }

    // MARK: - 鼠标

    override func mouseDown(with event: NSEvent) {
        Self.trackingOwnMouse = true
        downPoint = event.locationInWindow
        dragStarted = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragStarted, let down = downPoint, let controller, let item else { return }
        let now = event.locationInWindow
        guard hypot(now.x - down.x, now.y - down.y) >= 4 else { return }
        guard let draggingItems = controller.makeDraggingItems(for: item.id, anchorView: self),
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
            Self.trackingOwnMouse = false
        }
        guard let down = downPoint, !dragStarted, let item else { return }
        guard hypot(event.locationInWindow.x - down.x, event.locationInWindow.y - down.y) < 4 else { return }
        if event.clickCount >= 2 {
            controller?.openItem(item)
        } else {
            controller?.handleIconClick(itemID: item.id, command: event.modifierFlags.contains(.command))
        }
    }

    // MARK: - 右键菜单

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let item, let controller else { return nil }
        controller.prepareContextMenu(itemID: item.id)
        let selected = controller.selectedIDs
        let multi = selected.count > 1
        let menu = NSMenu()
        if !multi {
            let preview = NSMenuItem(title: "预览", action: #selector(menuPreview), keyEquivalent: "")
            preview.target = self
            menu.addItem(preview)
            let open = NSMenuItem(title: "打开", action: #selector(menuOpen), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
            menu.addItem(.separator())
        }
        let remove = NSMenuItem(
            title: multi ? "清除所选（\(selected.count) 项）" : "清除（不删除源文件）",
            action: #selector(menuRemove),
            keyEquivalent: ""
        )
        remove.target = self
        menu.addItem(remove)
        let downloadable = controller.store.items.filter { selected.contains($0.id) && $0.isFromDownloads }
        if !downloadable.isEmpty {
            let deleteTitle = multi ? "删除所选源文件（\(downloadable.count) 项，移到废纸篓）" : "删除源文件（移到废纸篓）"
            let delete = NSMenuItem(title: deleteTitle, action: #selector(menuDeleteSource), keyEquivalent: "")
            delete.target = self
            menu.addItem(delete)
        }
        return menu
    }

    @objc private func menuPreview() {
        guard let item else { return }
        controller?.preview(itemID: item.id)
    }

    @objc private func menuOpen() {
        guard let item else { return }
        controller?.openItem(item)
    }

    @objc private func menuRemove() {
        guard let item, let controller else { return }
        if controller.selectedIDs.contains(item.id), controller.selectedIDs.count > 1 {
            controller.clearItems(controller.selectedIDs)
        } else {
            controller.removeItem(item.id)
        }
    }

    @objc private func menuDeleteSource() {
        guard let item, let controller else { return }
        if controller.selectedIDs.contains(item.id), controller.selectedIDs.count > 1 {
            controller.deleteSourceFiles(controller.selectedIDs)
        } else {
            controller.deleteSourceFiles([item.id])
        }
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
        Self.trackingOwnMouse = false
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
            if let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data) {
                if let png = rep.representation(using: .png, properties: [:]) {
                    pb.setData(png, forType: .png)
                }
                if let tiff = rep.representation(using: .tiff, properties: [:]) {
                    pb.setData(tiff, forType: .tiff)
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

/// 给图标格子准备显示的图片。
enum NotchShelfIcons {
    private static var badgeCache: [String: NSImage] = [:]
    private static var badgeMissing: Set<String> = []
    /// 图片缩略图缓存（按暂存文件名），避免每次界面刷新都从磁盘重读原图、按原分辨率重绘
    private static var thumbnailCache: [String: NSImage] = [:]
    /// 外部图片文件（如下载的图片）缩略图缓存，键 = 路径|修改时间
    private static var fileThumbnailCache: [String: NSImage] = [:]

    @MainActor
    static func image(for item: NotchShelfItem, store: NotchShelfStore, dark: Bool) -> NSImage {
        switch item.kind {
        case .file:
            if let path = store.filePath(for: item), FileManager.default.fileExists(atPath: path) {
                if isImageFile(path) {
                    if let thumb = fileThumbnail(path: path) { return thumb }
                }
                return NSWorkspace.shared.icon(forFile: path)
            }
            return symbol("doc.fill", dark: dark)
        case .image:
            if let name = item.storedFileName {
                if let cached = thumbnailCache[name] { return cached }
                if let url = store.storedURL(for: item), let thumb = thumbnail(for: url) {
                    thumbnailCache[name] = thumb
                    return thumb
                }
            }
            return symbol("photo", dark: dark)
        case .text:
            return symbol("doc.text.fill", dark: dark)
        case .link:
            return symbol("link.circle.fill", dark: dark)
        }
    }

    /// 来源 App 的小图标（按 bundleID 查一次缓存）
    @MainActor
    static func sourceAppBadge(bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = badgeCache[bundleID] { return cached }
        if badgeMissing.contains(bundleID) { return nil }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            badgeMissing.insert(bundleID)
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        badgeCache[bundleID] = icon
        return icon
    }

    @MainActor
    static func invalidateThumbnail(fileName: String) {
        thumbnailCache.removeValue(forKey: fileName)
    }

    private static func isImageFile(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .image)
    }

    /// 外部图片文件按需生成缩略图，按「路径 + 修改时间」缓存；覆盖写入同名文件后会重新生成
    @MainActor
    private static func fileThumbnail(path: String) -> NSImage? {
        let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)
            .flatMap { $0 }?.timeIntervalSince1970 ?? 0
        let key = "\(path)|\(modified)"
        if let cached = fileThumbnailCache[key] { return cached }
        guard let thumb = thumbnail(for: URL(fileURLWithPath: path)) else { return nil }
        if fileThumbnailCache.count > 120 { fileThumbnailCache.removeAll() }
        fileThumbnailCache[key] = thumb
        return thumb
    }

    /// 生成最长边不超过 160px 的缩略图（用 ImageIO 直接解码缩小，不把整张原图读进内存）
    private static func thumbnail(for url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        return nil
    }

    /// 符号图标：深底用白色、浅底用深墨色
    private static func symbol(_ name: String, dark: Bool) -> NSImage {
        let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        let config = NSImage.SymbolConfiguration(pointSize: 30, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [AdaptiveInk.symbol(dark)]))
        return base?.withSymbolConfiguration(config) ?? NSImage(size: NSSize(width: 34, height: 34))
    }
}