import AppKit
import UniformTypeIdentifiers

/// 刘海暂存架的接收入口：把一个拖拽 pasteboard 解析成暂存卡片。
/// 优先级：文件承诺 → 本地文件 URL → 图片数据 → 网页链接 → 文本。
@MainActor
final class NotchShelfDropHandler {
    private unowned let controller: NotchShelfController
    private let store: NotchShelfStore
    private let fm = FileManager.default

    private let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.liu.onebox.notchShelf.promise"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    private var pendingPromises: [UUID: DispatchWorkItem] = [:]
    private var dropSourceBundleID: String?
    private var dropSourceName: String?

    init(controller: NotchShelfController) {
        self.controller = controller
        self.store = controller.store
    }

    func handleDrop(pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        if types.contains(NotchDropTypes.internalMarker) { return false }
        recordDropSource()
        let items = pasteboard.pasteboardItems ?? []
        NotchDebugLog.shared.log(
            "drop items=\(items.count) types=\(types.map(\.rawValue).joined(separator: ","))"
        )

        var handled = false

        // 1. 文件承诺：Safari / Chrome 网页图片、照片等
        let receivers = (pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver]) ?? []
        if !receivers.isEmpty {
            NotchDebugLog.shared.log("promise receivers=\(receivers.count)")
            receivePromises(receivers)
            handled = true
        }

        // 2. 逐个 item 处理其余类型
        for item in items {
            let itemTypes = item.types
            if NotchDropTypes.hasPromise(itemTypes) { continue }
            if importItem(item) { handled = true }
        }

        if handled {
            store.refreshAvailability()
        }
        return handled
    }

    /// 拖入那一刻的前台应用就是来源应用（暂存架面板不激活，不会抢走前台）
    private func recordDropSource() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else {
            dropSourceBundleID = nil
            dropSourceName = nil
            return
        }
        dropSourceBundleID = app.bundleIdentifier
        dropSourceName = app.localizedName
    }

    private func applySource(to item: inout NotchShelfItem) {
        item.sourceAppBundleID = dropSourceBundleID
        item.sourceAppName = dropSourceName
    }

    // MARK: - 单个 pasteboard item

    private func importItem(_ item: NSPasteboardItem) -> Bool {
        let types = item.types

        // 本地文件 / 文件夹 URL
        if let fileString = item.string(forType: .fileURL),
           let url = URL(string: fileString),
           url.isFileURL {
            addExternalFile(url)
            return true
        }
        // 旧式多文件列表（部分来源一次拖多个文件时只有这一种类型）
        if let paths = item.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String],
           !paths.isEmpty {
            for path in paths {
                addExternalFile(URL(fileURLWithPath: path))
            }
            return true
        }

        // 实际图片数据（网页图片拖拽常见）
        if let image = readImage(from: item, types: types) {
            addImage(data: image.data, fileExtension: image.ext)
            return true
        }

        // 网页链接（http/https）。注意：纯文本拖拽一般不带 public.url
        if let urlString = item.string(forType: NotchDropTypes.url),
           let url = URL(string: urlString),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            let title = item.string(forType: NSPasteboard.PasteboardType("public.url-name"))
            addLink(url: url, title: title)
            return true
        }

        // 文本
        if let text = item.string(forType: .string) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                addText(trimmed)
                return true
            }
        }
        return false
    }

    // MARK: - 四类内容

    private func addExternalFile(_ url: URL) {
        let path = url.path
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory) else {
            NotchDebugLog.shared.log("drop file missing")
            return
        }
        let ext = url.pathExtension.uppercased()
        let detail = isDirectory.boolValue ? "文件夹" : (ext.isEmpty ? "文件" : ext)
        var item = NotchShelfItem(
            kind: .file,
            title: url.lastPathComponent,
            detail: detail,
            externalPath: path
        )
        applySource(to: &item)
        add(item)
        NotchDebugLog.shared.log("added file isDir=\(isDirectory.boolValue) itemCount=\(store.items.count)")
    }

    private func readImage(from item: NSPasteboardItem, types: [NSPasteboard.PasteboardType]) -> (data: Data, ext: String)? {
        if let data = item.data(forType: .png) {
            return (data, "png")
        }
        if let data = item.data(forType: NotchDropTypes.jpeg) {
            return (data, "jpg")
        }
        if let data = item.data(forType: NotchDropTypes.gif) {
            return (data, "gif")
        }
        if let data = item.data(forType: .tiff) {
            if let png = Self.convertToPNG(data) { return (png, "png") }
            return (data, "tiff")
        }
        if types.contains(NotchDropTypes.image), let data = item.data(forType: NotchDropTypes.image) {
            if let png = Self.convertToPNG(data) { return (png, "png") }
        }
        return nil
    }

    private func addImage(data: Data, fileExtension: String) {
        guard store.items.count < NotchShelfStore.maxItems else {
            controller.showMessage(NotchShelfError.shelfFull.errorDescription ?? "暂存架已满")
            return
        }
        do {
            let fileName = try store.adoptImageData(
                data,
                fileExtension: fileExtension,
                suggestedName: "拖入的图片.\(fileExtension)"
            )
            let sizeText = Self.pixelSizeText(data: data)
            var item = NotchShelfItem(
                kind: .image,
                title: fileName,
                detail: sizeText ?? "图片",
                storedFileName: fileName
            )
            applySource(to: &item)
            do {
                try store.add(item)
                NotchDebugLog.shared.log("added image bytes=\(data.count) itemCount=\(store.items.count)")
            } catch {
                try? fm.removeItem(at: AppPaths.notchShelfFilesDirectory.appendingPathComponent(fileName))
                throw error
            }
        } catch {
            NotchDebugLog.shared.log("add image failed: \(error.localizedDescription)")
            controller.showMessage(error.localizedDescription)
        }
    }

    private func addLink(url: URL, title: String?) {
        let host = url.host ?? url.absoluteString
        let cleanTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) ? host : title!
        var item = NotchShelfItem(
            kind: .link,
            title: cleanTitle,
            detail: host,
            urlString: url.absoluteString
        )
        applySource(to: &item)
        add(item)
        NotchDebugLog.shared.log("added link host=\(host) itemCount=\(store.items.count)")
    }

    private func addText(_ text: String) {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let title = String(firstLine.prefix(60))
        var item = NotchShelfItem(
            kind: .text,
            title: title,
            detail: "\(text.count) 字",
            text: text
        )
        applySource(to: &item)
        add(item)
        NotchDebugLog.shared.log("added text chars=\(text.count) itemCount=\(store.items.count)")
    }

    private func add(_ item: NotchShelfItem) {
        do {
            try store.add(item)
        } catch {
            controller.showMessage(error.localizedDescription)
        }
    }

    // MARK: - 文件承诺

    private func receivePromises(_ receivers: [NSFilePromiseReceiver]) {
        let sourceBundleID = dropSourceBundleID
        let sourceName = dropSourceName
        for receiver in receivers {
            let staging = AppPaths.notchShelfTmpDirectory.appendingPathComponent(UUID().uuidString)
            do {
                try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            } catch {
                controller.showMessage("无法创建接收目录")
                continue
            }
            let token = UUID()
            controller.receivingCount += 1
            NotchDebugLog.shared.log("promise start count=\(controller.receivingCount)")
            // 兜底超时：来源异常导致承诺一直不落地时，不能把面板永久卡在“正在接收”
            let watchdog = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    self?.promiseTimedOut(token: token, staging: staging)
                }
            }
            pendingPromises[token] = watchdog
            DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: watchdog)
            receiver.receivePromisedFiles(
                atDestination: staging,
                options: [:],
                operationQueue: promiseQueue
            ) { [weak self] fileURL, error in
                let receivedURL = fileURL
                let receiveError = error
                Task { @MainActor in
                    self?.finishPromise(token: token, receivedURL: receivedURL, error: receiveError, staging: staging,
                                        sourceBundleID: sourceBundleID, sourceName: sourceName)
                }
            }
        }
    }

    private func promiseTimedOut(token: UUID, staging: URL) {
        guard pendingPromises.removeValue(forKey: token) != nil else { return }
        try? fm.removeItem(at: staging)
        controller.receivingCount = max(0, controller.receivingCount - 1)
        controller.showMessage("接收超时，请重新拖入")
        NotchDebugLog.shared.log("promise timeout remaining=\(controller.receivingCount)")
        controller.promiseReceiveDidFinish()
    }

    private func finishPromise(token: UUID, receivedURL: URL?, error: Error?, staging: URL,
                               sourceBundleID: String?, sourceName: String?) {
        guard let watchdog = pendingPromises.removeValue(forKey: token) else {
            // 已经超时并清过场
            try? fm.removeItem(at: staging)
            return
        }
        watchdog.cancel()
        defer {
            try? fm.removeItem(at: staging)
            controller.receivingCount = max(0, controller.receivingCount - 1)
            NotchDebugLog.shared.log("promise finish remaining=\(controller.receivingCount)")
            controller.promiseReceiveDidFinish()
        }

        if let error {
            NotchDebugLog.shared.log("promise failed code=\((error as NSError).code)")
            controller.showMessage("接收失败：\(error.localizedDescription)")
            return
        }
        guard let receivedURL else {
            controller.showMessage("接收失败：来源没有提供文件")
            return
        }

        let size = ((try? fm.attributesOfItem(atPath: receivedURL.path))?[.size] as? Int64) ?? 0
        NotchDebugLog.shared.log("promise received bytes=\(size) ext=\(receivedURL.pathExtension)")

        guard store.items.count < NotchShelfStore.maxItems else {
            controller.showMessage(NotchShelfError.shelfFull.errorDescription ?? "暂存架已满")
            return
        }
        do {
            let fileName = try store.adoptOwnedFile(
                from: receivedURL,
                suggestedName: receivedURL.lastPathComponent
            )
            let ext = (fileName as NSString).pathExtension.lowercased()
            let isImage = !ext.isEmpty && (UTType(filenameExtension: ext)?.conforms(to: .image) ?? false)

            var item: NotchShelfItem
            if isImage {
                let data = try? Data(contentsOf: AppPaths.notchShelfFilesDirectory.appendingPathComponent(fileName))
                item = NotchShelfItem(
                    kind: .image,
                    title: fileName,
                    detail: data.flatMap { Self.pixelSizeText(data: $0) } ?? "图片",
                    storedFileName: fileName
                )
            } else {
                let isDir = (try? AppPaths.notchShelfFilesDirectory
                    .appendingPathComponent(fileName)
                    .resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                item = NotchShelfItem(
                    kind: .file,
                    title: fileName,
                    detail: isDir ? "文件夹" : (ext.isEmpty ? "文件" : ext.uppercased()),
                    storedFileName: fileName
                )
            }
            item.sourceAppBundleID = sourceBundleID
            item.sourceAppName = sourceName
            do {
                try store.add(item)
                NotchDebugLog.shared.log("promise adopted kind=\(item.kind.rawValue) itemCount=\(store.items.count)")
            } catch {
                try? fm.removeItem(at: AppPaths.notchShelfFilesDirectory.appendingPathComponent(fileName))
                throw error
            }
        } catch {
            NotchDebugLog.shared.log("promise adopt failed: \(error.localizedDescription)")
            controller.showMessage("接收失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 工具

    private static func convertToPNG(_ data: Data) -> Data? {
        guard let rep = NSBitmapImageRep(data: data) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    private static func pixelSizeText(data: Data) -> String? {
        guard let rep = NSBitmapImageRep(data: data), rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return nil }
        return "\(rep.pixelsWide)×\(rep.pixelsHigh)"
    }
}