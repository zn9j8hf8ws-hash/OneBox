import AppKit
import Combine
import UniformTypeIdentifiers

/// 暂存架上的一张卡片。
struct NotchShelfItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case file    // 外部普通文件/文件夹，只存路径，不复制
        case image   // 保存到 OneBox 暂存目录的图片副本
        case text    // 纯文本
        case link    // 网址
    }

    var id = UUID()
    var kind: Kind
    var createdAt = Date()
    var title: String
    var detail: String?
    /// 外部文件或文件夹的绝对路径（kind == .file）
    var externalPath: String?
    /// 自己暂存目录里的文件名（kind == .image）
    var storedFileName: String?
    /// 文本正文（kind == .text）
    var text: String?
    /// 网址（kind == .link）
    var urlString: String?
    /// 外部原文件当前不可访问
    var unavailable: Bool = false
    /// 拖入时来源 App（用于角标，旧数据没有这两个字段）
    var sourceAppBundleID: String?
    var sourceAppName: String?
    /// 来源标记："download" 表示下载监控自动加进来的（可提供“删除源文件”）
    var origin: String?

    var isFromDownloads: Bool { origin == "download" }
}

enum NotchShelfError: LocalizedError {
    case shelfFull
    case singleFileTooLarge
    case storageQuotaExceeded
    case badName

    var errorDescription: String? {
        switch self {
        case .shelfFull:
            return "暂存架已满（最多 \(NotchShelfStore.maxItems) 项），请先移除一些内容"
        case .singleFileTooLarge:
            return "单个文件超过 1GB，放不进暂存目录"
        case .storageQuotaExceeded:
            return "暂存目录已接近 2GB 上限，请先清空一些图片"
        case .badName:
            return "文件名无效"
        }
    }
}

@MainActor
final class NotchShelfStore: ObservableObject {
    static let maxItems = 100
    static let maxTotalBytes: Int64 = 2 * 1024 * 1024 * 1024
    static let maxSingleBytes: Int64 = 1024 * 1024 * 1024

    @Published private(set) var items: [NotchShelfItem] = []

    private let fm = FileManager.default
    private var filesDirectory: URL { AppPaths.notchShelfFilesDirectory }
    private var tmpDirectory: URL { AppPaths.notchShelfTmpDirectory }
    private var storeURL: URL { AppPaths.notchShelfStoreURL }

    init() {
        load()
    }

    // MARK: - 持久化

    private func load() {
        var loaded: [NotchShelfItem] = []
        if let data = try? Data(contentsOf: storeURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let decoded = try? decoder.decode([NotchShelfItem].self, from: data) {
                loaded = decoded
            } else {
                NotchDebugLog.shared.log("shelf.json decode failed, starting empty")
            }
        }
        items = loaded
        refreshAvailability()
        cleanupOrphans()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(items)
            try data.write(to: storeURL, options: .atomic)
        } catch {
            NotchDebugLog.shared.log("shelf.json save failed: \(error.localizedDescription)")
        }
    }

    /// 启动时清理自己暂存目录里没有任何卡片引用的孤儿文件，以及残留的临时文件。
    /// 只动 NotchShelf 目录，绝不碰外部文件。
    private func cleanupOrphans() {
        let referenced = Set(items.compactMap(\.storedFileName))
        if let names = try? fm.contentsOfDirectory(atPath: filesDirectory.path) {
            for name in names where !referenced.contains(name) {
                try? fm.removeItem(at: filesDirectory.appendingPathComponent(name))
                NotchDebugLog.shared.log("cleanup orphan file")
            }
        }
        if let names = try? fm.contentsOfDirectory(atPath: tmpDirectory.path) {
            for name in names {
                try? fm.removeItem(at: tmpDirectory.appendingPathComponent(name))
            }
        }
    }

    /// 重新检查外部文件是否还在；原文件回来了自动恢复可用状态。
    func refreshAvailability() {
        var changed = false
        for index in items.indices {
            let shouldBeUnavailable: Bool
            switch items[index].kind {
            case .file:
                let path: String
                if let name = items[index].storedFileName {
                    path = filesDirectory.appendingPathComponent(name).path
                } else {
                    path = items[index].externalPath ?? ""
                }
                shouldBeUnavailable = path.isEmpty || !fm.fileExists(atPath: path)
            case .image:
                let name = items[index].storedFileName ?? ""
                shouldBeUnavailable = name.isEmpty || !fm.fileExists(atPath: filesDirectory.appendingPathComponent(name).path)
            case .text, .link:
                shouldBeUnavailable = false
            }
            if items[index].unavailable != shouldBeUnavailable {
                items[index].unavailable = shouldBeUnavailable
                changed = true
            }
        }
        if changed { save() }
    }

    // MARK: - 增删

    func add(_ item: NotchShelfItem) throws {
        guard items.count < Self.maxItems else { throw NotchShelfError.shelfFull }
        items.append(item)
        save()
    }

    /// 下载监控自动放入：只记路径，不复制、不移动源文件；同一路径已在架子上则跳过
    @discardableResult
    func addDownloadFile(_ url: URL) -> Bool {
        let path = url.path
        if items.contains(where: { $0.kind == .file && $0.externalPath == path }) {
            refreshAvailability()
            return true
        }
        guard items.count < Self.maxItems else {
            NotchDebugLog.shared.log("shelf full, skip download \(url.lastPathComponent)")
            return false
        }
        let item = NotchShelfItem(
            kind: .file,
            title: url.lastPathComponent,
            detail: url.deletingLastPathComponent().path,
            externalPath: path,
            origin: "download"
        )
        items.append(item)
        save()
        return true
    }

    func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: index)
        deleteOwnedFileIfNeeded(item)
        save()
    }

    func remove(ids: Set<UUID>) {
        let targets = items.filter { ids.contains($0.id) }
        guard !targets.isEmpty else { return }
        for item in targets { deleteOwnedFileIfNeeded(item) }
        items.removeAll { ids.contains($0.id) }
        save()
    }

    /// 清空暂存架：只删自己暂存目录里的图片副本，外部原文件绝不动。
    func clearAll() {
        for item in items {
            deleteOwnedFileIfNeeded(item)
        }
        items.removeAll()
        save()
    }

    private func deleteOwnedFileIfNeeded(_ item: NotchShelfItem) {
        guard let name = item.storedFileName else { return }
        NotchShelfIcons.invalidateThumbnail(fileName: name)
        try? fm.removeItem(at: filesDirectory.appendingPathComponent(name))
    }

    // MARK: - 自己暂存目录里的文件

    /// 自己暂存目录里的文件（图片副本、文件承诺落地的文件）
    func storedURL(for item: NotchShelfItem) -> URL? {
        guard let name = item.storedFileName else { return nil }
        return filesDirectory.appendingPathComponent(name)
    }

    /// 文件类卡片在本机的真实路径：自己暂存的文件优先，否则是外部原文件
    func filePath(for item: NotchShelfItem) -> String? {
        if let name = item.storedFileName {
            return filesDirectory.appendingPathComponent(name).path
        }
        return item.externalPath
    }

    /// 自己暂存文件当前总大小
    func ownedFilesBytes() -> Int64 {
        guard let names = try? fm.contentsOfDirectory(atPath: filesDirectory.path) else { return 0 }
        var total: Int64 = 0
        for name in names {
            let path = filesDirectory.appendingPathComponent(name).path
            if let attrs = try? fm.attributesOfItem(atPath: path),
               let size = attrs[.size] as? Int64 {
                total += size
            }
        }
        return total
    }

    /// 把一个临时文件收进自己的暂存目录：查容量 → 洗文件名 → 重名加序号 → 原子移动。
    /// 返回最终文件名。
    func adoptOwnedFile(from tempURL: URL, suggestedName: String) throws -> String {
        let size = ((try? fm.attributesOfItem(atPath: tempURL.path))?[.size] as? Int64) ?? 0
        guard size <= Self.maxSingleBytes else { throw NotchShelfError.singleFileTooLarge }
        let current = ownedFilesBytes()
        guard current + size <= Self.maxTotalBytes else { throw NotchShelfError.storageQuotaExceeded }

        let clean = Self.sanitizeFileName(suggestedName.isEmpty ? tempURL.lastPathComponent : suggestedName)
        let unique = Self.uniqueFileName(clean, in: filesDirectory, fm: fm)
        let target = filesDirectory.appendingPathComponent(unique)
        try fm.moveItem(at: tempURL, to: target)
        return unique
    }

    /// 直接写入图片数据到自己暂存目录（走临时文件，成功再原子改名）。
    func adoptImageData(_ data: Data, fileExtension: String, suggestedName: String) throws -> String {
        let tmp = tmpDirectory.appendingPathComponent(UUID().uuidString + "." + fileExtension)
        try data.write(to: tmp, options: .atomic)
        do {
            return try adoptOwnedFile(from: tmp, suggestedName: suggestedName)
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    // MARK: - 文件名处理

    /// 去掉路径分隔符、控制字符、".."，限制长度，防止路径穿越。
    nonisolated static func sanitizeFileName(_ raw: String) -> String {
        var name = raw.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\0", with: "")
        name = name.replacingOccurrences(of: "..", with: "_")
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if name.isEmpty { name = "未命名" }
        if name.count > 120 {
            let ext = (name as NSString).pathExtension
            let base = (name as NSString).deletingPathExtension
            let trimmed = String(base.prefix(100))
            name = ext.isEmpty ? trimmed : "\(trimmed).\(ext)"
        }
        return name
    }

    nonisolated static func uniqueFileName(_ name: String, in directory: URL, fm: FileManager) -> String {
        let ns = name as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        var candidate = name
        var counter = 2
        while fm.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            candidate = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
            counter += 1
        }
        return candidate
    }
}