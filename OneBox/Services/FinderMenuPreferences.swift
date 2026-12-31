import Foundation

/// 右键菜单里显示哪些项。设置界面负责写，Finder 扩展负责读。
/// 扩展是独立进程，为了不引入 App Group，这里用一个固定位置的 JSON 文件做共享。
struct FinderMenuPreferences: Codable, Equatable {
    var showNew = true
    var newSpreadsheet = true
    var newDocument = true
    var newText = true
    var newMarkdown = true
    var showCopyName = true
    var showCopyPath = true
    var showPrint = true
    var showStore = true

    var showsAnyNewKind: Bool {
        newSpreadsheet || newDocument || newText || newMarkdown
    }

    /// 旧版 JSON 没有 newMarkdown 字段，缺字段时按默认 true 处理，避免升级后把用户改过的其他开关重置
    init() {}

    private enum CodingKeys: String, CodingKey {
        case showNew, newSpreadsheet, newDocument, newText, newMarkdown
        case showCopyName, showCopyPath, showPrint, showStore
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showNew = try c.decodeIfPresent(Bool.self, forKey: .showNew) ?? true
        newSpreadsheet = try c.decodeIfPresent(Bool.self, forKey: .newSpreadsheet) ?? true
        newDocument = try c.decodeIfPresent(Bool.self, forKey: .newDocument) ?? true
        newText = try c.decodeIfPresent(Bool.self, forKey: .newText) ?? true
        newMarkdown = try c.decodeIfPresent(Bool.self, forKey: .newMarkdown) ?? true
        showCopyName = try c.decodeIfPresent(Bool.self, forKey: .showCopyName) ?? true
        showCopyPath = try c.decodeIfPresent(Bool.self, forKey: .showCopyPath) ?? true
        showPrint = try c.decodeIfPresent(Bool.self, forKey: .showPrint) ?? true
        showStore = try c.decodeIfPresent(Bool.self, forKey: .showStore) ?? true
    }

    /// 放在 Finder 扩展自己的沙盒容器里：扩展是沙盒进程，只能读自己的容器，
    /// 主程序不受沙盒限制，可以写进去。这样两边都能访问，又不需要 App Group。
    ///
    /// 注意：两端必须用不同的方式算路径。沙盒进程里 `homeDirectoryForCurrentUser`
    /// 返回的是容器目录而不是 /Users/xxx，直接拼 "Library/Containers/..." 会得到
    /// 一条不存在的路径，`load()` 于是静默回退成默认值——所有开关都不生效。
    static var fileURL: URL {
        let supportDirectory: URL
        if Bundle.main.bundlePath.hasSuffix(".appex") {
            // 扩展：沙盒里的 Application Support 就是自己的容器
            supportDirectory = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
        } else {
            // 主程序：不在沙盒，直接写扩展容器的绝对路径
            supportDirectory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Containers/com.liu.onebox.FinderSyncExt/Data", isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        }
        return supportDirectory
            .appendingPathComponent("OneBox", isDirectory: true)
            .appendingPathComponent("finder-menu.json")
    }

    static func load() -> FinderMenuPreferences {
        guard let data = try? Data(contentsOf: fileURL),
              let value = try? JSONDecoder().decode(FinderMenuPreferences.self, from: data) else {
            return FinderMenuPreferences()
        }
        return value
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        let directory = Self.fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    func isNewKindEnabled(_ kind: NewFileKind) -> Bool {
        switch kind {
        case .spreadsheet: return newSpreadsheet
        case .document: return newDocument
        case .text: return newText
        case .markdown: return newMarkdown
        }
    }
}
