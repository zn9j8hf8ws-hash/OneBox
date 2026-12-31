import Cocoa
import os
import FinderSync

/// Finder 右键菜单。这里只负责显示菜单和把点击转成一条请求，
/// 真正的新建、写库、打印全部交给主程序，扩展不碰文件内容也不碰数据库。
///
/// 菜单按用户要求做成平的，所有功能直接挂在返回的菜单上，少一次展开。
/// Finder 会把菜单项复制后再投递，representedObject 存活不了，只有 tag 能带回点击。
/// 参考 RClick：NSMenuItem.tag 存序号，点击时按 tag 反查命令。
enum FinderMenuCommand: Int {
    case newSpreadsheet = 1
    case newDocument = 2
    case newText = 3
    case copyNames = 4
    case copyPaths = 5
    case print = 6
    case store = 7
    case newMarkdown = 8

    static func newFile(_ kind: NewFileKind) -> FinderMenuCommand {
        switch kind {
        case .spreadsheet: return .newSpreadsheet
        case .document: return .newDocument
        case .text: return .newText
        case .markdown: return .newMarkdown
        }
    }

    var newFileKind: NewFileKind? {
        switch self {
        case .newSpreadsheet: return .spreadsheet
        case .newDocument: return .document
        case .newText: return .text
        case .newMarkdown: return .markdown
        default: return nil
        }
    }
}

final class FinderSync: FIFinderSync {

    private let logger = Logger(subsystem: "com.liu.onebox", category: "FinderSyncExt")
    private var ackObserver: NSObjectProtocol?
    private var ackTimer: Timer?
    private var pendingAckID: String?

    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
        ackObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(BridgeChannel.ackName),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let identifier = notification.userInfo?["id"] as? String,
                  identifier == self.pendingAckID else { return }
            self.ackTimer?.invalidate()
            self.ackTimer = nil
            self.pendingAckID = nil
        }
    }

    deinit {
        if let ackObserver {
            DistributedNotificationCenter.default().removeObserver(ackObserver)
        }
        ackTimer?.invalidate()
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

    private func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "")
        menu.autoenablesItems = false

        let preferences = FinderMenuPreferences.load()
        let configPath = FinderMenuPreferences.fileURL.path
        let configSummary = "\(preferences.showNew)|\(preferences.newDocument)|\(preferences.newText)|\(preferences.newMarkdown)"
        logger.info("menu config: \(configPath, privacy: .public) show= \(configSummary, privacy: .public)")
        let hasSelection = !selectedURLs.isEmpty
        let hasDirectory = targetDirectory != nil

        if preferences.showNew {
            for kind in NewFileKind.allCases where preferences.isNewKindEnabled(kind) {
                menu.addItem(actionItem(kind.menuTitle, command: .newFile(kind), enabled: hasDirectory))
            }
        }

        if preferences.showCopyName || preferences.showCopyPath {
            if preferences.showCopyName {
                menu.addItem(actionItem("复制文件名", command: .copyNames, enabled: true))
            }
            if preferences.showCopyPath {
                menu.addItem(actionItem("复制完整路径", command: .copyPaths, enabled: true))
            }
        }

        if preferences.showPrint {
            menu.addItem(actionItem("批量打印…", command: .print, enabled: hasSelection))
        }

        if hasSelection && preferences.showStore {
            menu.addItem(actionItem("存入 OneBox", command: .store, enabled: true))
        }

        return menu
    }

    private func actionItem(_ title: String, command: FinderMenuCommand, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(performAction(_:)), keyEquivalent: "")
        item.target = self
        item.tag = command.rawValue
        item.isEnabled = enabled
        return item
    }

    // MARK: - 动作

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let command = FinderMenuCommand(rawValue: sender.tag) else {
            logger.error("click without command: tag=\(sender.tag)")
            return
        }
        logger.info("click: \(String(describing: command))")

        if let kind = command.newFileKind {
            submit(BridgeRequest(
                action: "new",
                type: kind.rawValue,
                directory: targetDirectory?.path,
                items: nil,
                text: nil
            ))
            return
        }

        switch command {
        case .copyNames:
            copyToPasteboard(paths: false)
        case .copyPaths:
            copyToPasteboard(paths: true)
        case .print:
            guard !selectedURLs.isEmpty else { return }
            submit(BridgeRequest(
                action: "print",
                type: nil,
                directory: nil,
                items: selectedURLs.map(\.path),
                text: nil
            ))
        case .store:
            guard !selectedURLs.isEmpty else { return }
            submit(BridgeRequest(
                action: "store",
                type: nil,
                directory: nil,
                items: selectedURLs.map(\.path),
                text: nil
            ))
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

    /// 分布式通知是主路，onebox:// 是兜底。两条都发，主程序按 id 去重。
    /// 2.5 秒内没收到回执就明确告诉用户，不再出现「点了没反应」。
    private func submit(_ request: BridgeRequest) {
        let detail = "\(request.action)|\(request.type ?? "-")|\(request.directory ?? "-")"
        logger.info("submit: \(detail, privacy: .public)")
        BridgeChannel.submit(request)
        if let url = BridgeChannel.url(for: request) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.open(url, configuration: configuration, completionHandler: nil)
        }

        pendingAckID = request.id
        ackTimer?.invalidate()
        ackTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            guard let self, self.pendingAckID != nil else { return }
            self.pendingAckID = nil
            let alert = NSAlert()
            alert.messageText = "OneBox 没有响应"
            alert.informativeText = "操作可能没有执行。请确认 OneBox 正在运行（菜单栏有图标），再试一次。"
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
    }
}
