import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// Finder 扩展与主程序之间的唯一执行者：扩展只投递请求，落盘、写库、弹窗全部在这里完成。
/// 因此扩展不需要读数据库、不需要 App Group，数据目录也不需要迁移。
@MainActor
final class FinderBridge {
    static let scheme = "onebox"

    private let database: ClipDatabase
    private let imageStore: ImageStore
    private let viewModel: HistoryViewModel
    private let toast: (String) -> Void
    private var printCoordinator: PrintCoordinator?
    private var handledIDs: [String: Date] = [:]

    init(
        database: ClipDatabase,
        imageStore: ImageStore,
        viewModel: HistoryViewModel,
        toast: @escaping (String) -> Void
    ) {
        self.database = database
        self.imageStore = imageStore
        self.viewModel = viewModel
        self.toast = toast
    }

    /// 处理扩展发来的请求，同一个 id 只执行一次（通知与 URL 会各来一遍）。
    func handle(_ request: BridgeRequest) {
        let now = Date()
        handledIDs = handledIDs.filter { now.timeIntervalSince($0.value) < 30 }
        guard handledIDs[request.id] == nil else { return }
        handledIDs[request.id] = now
        perform(request)
        BridgeChannel.acknowledge(request.id)
    }

    private func perform(_ request: BridgeRequest) {
        switch request.action {
        case "new":
            guard let type = request.type,
                  let kind = NewFileKind(rawValue: type),
                  let directory = request.directory, !directory.isEmpty else { return }
            createFile(kind: kind, directory: directory)
        case "store":
            store(paths: request.items ?? [])
        case "print":
            beginPrint(paths: request.items ?? [])
        case "toast":
            if let text = request.text, !text.isEmpty { toast(text) }
        default:
            break
        }
    }

    // MARK: - URL（命令行、快捷指令等外部调用仍然可用）

    func handle(_ url: URL) {
        guard url.scheme == Self.scheme else { return }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = components?.queryItems ?? []
        let identifier = items.first(where: { $0.name == "id" })?.value ?? UUID().uuidString
        switch url.host ?? "" {
        case "new":
            handle(BridgeRequest(
                id: identifier,
                action: "new",
                type: items.first(where: { $0.name == "type" })?.value,
                directory: items.first(where: { $0.name == "dir" })?.value,
                items: nil,
                text: nil
            ))
        case "store":
            handle(BridgeRequest(id: identifier, action: "store", items: items.filter { $0.name == "item" }.compactMap(\.value)))
        case "print":
            handle(BridgeRequest(id: identifier, action: "print", items: items.filter { $0.name == "item" }.compactMap(\.value)))
        case "toast":
            handle(BridgeRequest(id: identifier, action: "toast", text: items.first(where: { $0.name == "text" })?.value))
        default:
            break
        }
    }

    // MARK: - 新建文件

    private func createFile(kind: NewFileKind, directory: String) {
        do {
            let url = try NewFileMaker.make(kind: kind, in: URL(fileURLWithPath: directory, isDirectory: true))
            toast("已新建 \(url.lastPathComponent)")
        } catch {
            toast(error.localizedDescription)
        }
    }

    // MARK: - 存入 OneBox

    private func store(paths: [String]) {
        let paths = paths.filter { !$0.isEmpty }
        guard !paths.isEmpty else { return }

        var stored = 0
        var imageCount = 0
        for path in paths {
            let url = URL(fileURLWithPath: path)
            guard let item = makeClip(for: url) else { continue }
            if (try? database.upsert(item)) != nil {
                stored += 1
                if item.kind == .image { imageCount += 1 }
            }
        }

        guard stored > 0 else {
            toast("存入失败：文件不可读")
            return
        }
        viewModel.reloadAll()
        toast(imageCount > 0 && imageCount == stored ? "已存入 \(stored) 张图片" : "已存入 \(stored) 项")
    }

    private func makeClip(for url: URL) -> ClipItem? {
        let isImage = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .image) ?? false
        if isImage, let data = try? Data(contentsOf: url),
           let stored = imageStore.saveImage(data: data, hash: SHA256.hash(data: data).hexString) {
            return ClipItem(
                id: 0,
                kind: .image,
                text: "",
                imagePath: stored,
                rtfPath: nil,
                filePaths: [],
                sourceApp: "OneBox",
                sourceBundleID: Bundle.main.bundleIdentifier,
                createdAt: Date(),
                isPinned: false,
                hash: SHA256.hash(data: Data("image\n\(stored)".utf8)).hexString,
                useCount: 1
            )
        }

        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return ClipItem(
            id: 0,
            kind: .file,
            text: "",
            imagePath: nil,
            rtfPath: nil,
            filePaths: [url.path],
            sourceApp: "OneBox",
            sourceBundleID: Bundle.main.bundleIdentifier,
            createdAt: Date(),
            isPinned: false,
            hash: SHA256.hash(data: Data("file\n\(url.path)".utf8)).hexString,
            useCount: 1
        )
    }

    // MARK: - 批量打印

    private func beginPrint(paths: [String]) {
        let paths = paths.filter { !$0.isEmpty }
        guard !paths.isEmpty else { return }
        if printCoordinator == nil {
            printCoordinator = PrintCoordinator()
        }
        printCoordinator?.present(urls: paths.map { URL(fileURLWithPath: $0) })
    }
}

extension SHA256.Digest {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
