import Foundation

/// 右键菜单里显示哪些项。设置界面负责写，Finder 扩展负责读。
/// 扩展是独立进程，为了不引入 App Group，这里用一个固定位置的 JSON 文件做共享。
struct FinderMenuPreferences: Codable, Equatable {
    var showNew = true
    var newSpreadsheet = true
    var newDocument = true
    var newText = true
    var showCopyName = true
    var showCopyPath = true
    var showPrint = true
    var showStore = true

    var showsAnyNewKind: Bool {
        newSpreadsheet || newDocument || newText
    }

    /// 放在 Finder 扩展自己的沙盒容器里：扩展是沙盒进程，只能读自己的容器，
    /// 主程序不受沙盒限制，可以写进去。这样两边都能访问，又不需要 App Group。
    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.liu.onebox.FinderSyncExt/Data", isDirectory: true)
            .appendingPathComponent("Library/Application Support/OneBox", isDirectory: true)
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
        }
    }
}
