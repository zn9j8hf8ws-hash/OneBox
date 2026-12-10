import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// Finder 扩展与主程序之间唯一的通道：扩展只发 URL，落盘、写库、弹窗全部由主程序完成。
/// 因此扩展不需要读数据库、不需要 App Group，数据目录也不需要迁移。
@MainActor
final class FinderBridge {
    static let scheme = "onebox"

    private let database: ClipDatabase
    private let imageStore: ImageStore
    private let viewModel: HistoryViewModel
    private let toast: (String) -> Void
    private var printCoordinator: PrintCoordinator?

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

    func handle(_ url: URL) {
        guard url.scheme == Self.scheme else { return }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = components?.queryItems ?? []
        let action = url.host ?? ""

        switch action {
        case "new":
            createFile(items: items)
        case "store":
            store(items: items)
        case "print":
            beginPrint(items: items)
        case "toast":
            if let text = items.first(where: { $0.name == "text" })?.value, !text.isEmpty {
                toast(text)
            }
        default:
            break
        }
    }

    // MARK: - 新建文件

    private func createFile(items: [URLQueryItem]) {
        guard
            let type = items.first(where: { $0.name == "type" })?.value,
            let kind = NewFileKind(rawValue: type),
            let directory = items.first(where: { $0.name == "dir" })?.value,
            !directory.isEmpty
        else { return }

        do {
            let url = try NewFileMaker.make(kind: kind, in: URL(fileURLWithPath: directory, isDirectory: true))
            toast("已新建 \(url.lastPathComponent)")
        } catch {
            toast(error.localizedDescription)
        }
    }

    // MARK: - 存入 OneBox

    private func store(items: [URLQueryItem]) {
        let paths = items.filter { $0.name == "item" }.compactMap(\.value).filter { !$0.isEmpty }
        guard !paths.isEmpty else { return }

        var stored = 0
        var imageCount = 0
        for path in paths {
            let url = URL(fileURLWithPath: path)
            let item = makeClip(for: url)
            guard let item else { continue }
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

    private func beginPrint(items: [URLQueryItem]) {
        let paths = items.filter { $0.name == "item" }.compactMap(\.value).filter { !$0.isEmpty }
        guard !paths.isEmpty else { return }
        let urls = paths.map { URL(fileURLWithPath: $0) }
        if printCoordinator == nil {
            printCoordinator = PrintCoordinator()
        }
        printCoordinator?.present(urls: urls)
    }
}

extension SHA256.Digest {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
