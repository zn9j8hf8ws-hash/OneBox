import Cocoa
import FinderSync

/// Finder 右键菜单。这里只负责显示菜单和把请求转成 onebox:// URL，
/// 真正的新建、写库、打印全部交给主程序，扩展不碰文件内容也不碰数据库。
final class FinderSync: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        switch menuKind {
        case .contextualMenuForItems, .contextualMenuForContainer:
            return makeMenu()
        default:
            return nil
        }
    }

    // MARK: - 菜单

    private var selectedURLs: [URL] {
        FIFinderSyncController.default().selectedItemURLs() ?? []
    }

    private var targetDirectory: URL? {
        FIFinderSyncController.default().targetedURL()
    }

    /// 扩展跑在沙盒里，判断不了外部目录的写权限，这里不做预判，
    /// 真正写不进去时由主程序给出明确提示。
    private var canWriteToTarget: Bool {
        targetDirectory != nil
    }

    private func makeMenu() -> NSMenu {
        let root = NSMenu(title: "")
        root.autoenablesItems = false

        let top = NSMenuItem(title: "OneBox", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "OneBox")
        submenu.autoenablesItems = false
        top.submenu = submenu
        root.addItem(top)

        let preferences = FinderMenuPreferences.load()

        if preferences.showNew && preferences.showsAnyNewKind {
            let newParent = NSMenuItem(title: "新建", action: nil, keyEquivalent: "")
            let newMenu = NSMenu(title: "新建")
            newMenu.autoenablesItems = false
            for kind in NewFileKind.allCases where preferences.isNewKindEnabled(kind) {
                let item = NSMenuItem(title: kind.menuTitle, action: #selector(performAction(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = "new:\(kind.rawValue)"
                item.isEnabled = canWriteToTarget
                newMenu.addItem(item)
            }
            newParent.submenu = newMenu
            newParent.isEnabled = canWriteToTarget
            submenu.addItem(newParent)
            submenu.addItem(.separator())
        }

        let hasSelection = !selectedURLs.isEmpty
        if preferences.showCopyName {
            submenu.addItem(actionItem("复制文件名", represented: "copy:names", enabled: true))
        }
        if preferences.showCopyPath {
            submenu.addItem(actionItem("复制完整路径", represented: "copy:paths", enabled: true))
        }

        if preferences.showPrint {
            submenu.addItem(.separator())
            submenu.addItem(actionItem("批量打印…", represented: "print", enabled: hasSelection))
        }

        if hasSelection && preferences.showStore {
            submenu.addItem(.separator())
            submenu.addItem(actionItem("存入 OneBox", represented: "store", enabled: true))
        }

        return root
    }

    private func actionItem(_ title: String, represented: String, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(performAction(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = represented
        item.isEnabled = enabled
        return item
    }

    // MARK: - 动作

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        let parts = raw.split(separator: ":").map(String.init)
        guard let command = parts.first else { return }

        switch command {
        case "new":
            guard let kind = parts.last, let directory = targetDirectory?.path else { return }
            send("new", items: [
                URLQueryItem(name: "type", value: kind),
                URLQueryItem(name: "dir", value: directory)
            ])
        case "copy":
            copyToPasteboard(paths: parts.last == "paths")
        case "print":
            guard !selectedURLs.isEmpty else { return }
            send("print", items: selectedURLs.map { URLQueryItem(name: "item", value: $0.path) })
        case "store":
            guard !selectedURLs.isEmpty else { return }
            send("store", items: selectedURLs.map { URLQueryItem(name: "item", value: $0.path) })
        default:
            break
        }
    }

    private func copyToPasteboard(paths: Bool) {
        let urls = selectedURLs
        let values: [String]
        if urls.isEmpty {
            guard let directory = targetDirectory else { return }
            values = [paths ? directory.path : directory.lastPathComponent]
        } else {
            values = urls.map { paths ? $0.path : $0.lastPathComponent }
        }
        guard !values.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(values.joined(separator: "\n"), forType: .string)
    }

    private func send(_ action: String, items: [URLQueryItem]) {
        var components = URLComponents()
        components.scheme = "onebox"
        components.host = action
        components.queryItems = items
        guard let url = components.url else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open(url, configuration: configuration, completionHandler: nil)
    }
}
