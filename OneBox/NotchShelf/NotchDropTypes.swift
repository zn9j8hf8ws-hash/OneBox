import AppKit
import UniformTypeIdentifiers

/// 刘海暂存架接收的拖拽数据类型与判定。
enum NotchDropTypes {
    static let filePromiseTypes: [NSPasteboard.PasteboardType] =
        NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static let png: NSPasteboard.PasteboardType = .png
    static let tiff: NSPasteboard.PasteboardType = .tiff
    static let jpeg = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
    static let gif = NSPasteboard.PasteboardType(UTType.gif.identifier)
    static let image = NSPasteboard.PasteboardType(UTType.image.identifier)
    static let url = NSPasteboard.PasteboardType(UTType.url.identifier)
    static let html = NSPasteboard.PasteboardType(UTType.html.identifier)

    static let imageTypes: [NSPasteboard.PasteboardType] = [png, tiff, jpeg, gif, image]

    /// 自己卡片拖出时带的私有类型，用来识别“这是暂存架自己的拖拽”，不重复接收。
    static let internalMarker = NSPasteboard.PasteboardType("com.liu.onebox.notchShelf.item")

    /// 接收视图注册的全部类型
    static let dropTypes: [NSPasteboard.PasteboardType] =
        filePromiseTypes + [.fileURL] + imageTypes + [url, .string, html]

    static func isImportable(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        let set = Set(types)
        if set.contains(internalMarker) { return false }
        if set.contains(.fileURL) || set.contains(url) || set.contains(.string) || set.contains(html) { return true }
        if !set.isDisjoint(with: filePromiseTypes) { return true }
        if !set.isDisjoint(with: imageTypes) { return true }
        return false
    }

    static func isImportable(_ typeNames: [String]) -> Bool {
        isImportable(typeNames.map { NSPasteboard.PasteboardType($0) })
    }

    static func hasPromise(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        types.contains { filePromiseTypes.contains($0) }
    }
}