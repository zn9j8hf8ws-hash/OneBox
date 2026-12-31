import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Carbon
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var database: ClipDatabase!
    private var imageStore: ImageStore!
    private var viewModel: HistoryViewModel!
    private var monitor: ClipboardMonitor!
    private var downloadMonitor: DownloadMonitor!
    private var retention: RetentionService!
    private var pasteboardService: PasteboardService!
    private var hotKeyManager: HotKeyManager!
    private var mainGlobalHotKeyMonitor: GlobalHotKeyMonitor!
    private var sequentialGlobalHotKeyMonitor: GlobalHotKeyMonitor!
    private var snippetsGlobalHotKeyMonitor: GlobalHotKeyMonitor!
    private var lastMainHotKeyAt = Date.distantPast
    private var lastSequentialHotKeyAt = Date.distantPast
    private var lastSnippetsHotKeyAt = Date.distantPast
    private var didShowAccessibilityAlert = false
    private let sequentialQueue = SequentialPasteQueue()
    private var mainWindowControllerStorage: MainWindowController?
    private var edgeDockingController: EdgeDockingController?
    private var capsuleController: CapsuleWindowController!
    private var quickLookController: QuickLookController!
    private var settingsWindowController: SettingsWindowController?
    private var snippetsWindowController: SnippetsWindowController?
    private var finderBridge: FinderBridge?
    private var bridgeObserver: NSObjectProtocol?
    private var settingsObserver: NSObjectProtocol?
    private var pinnedObserver: NSObjectProtocol?
    private var hotKeyObserver: NSObjectProtocol?
    private var downloadImportObserver: NSObjectProtocol?
    private var openSettingsObserver: NSObjectProtocol?
    private var showAboutObserver: NSObjectProtocol?
    private var openSnippetsObserver: NSObjectProtocol?
    private var dropImportObserver: NSObjectProtocol?
    private var deleteDownloadFilesObserver: NSObjectProtocol?
    private var deleteDownloadFileObserver: NSObjectProtocol?
    private var importTieZObserver: NSObjectProtocol?
    private var previousApp: NSRunningApplication?
    private var idleReleaseTimer: Timer?
    private var notchShelfController: NotchShelfController?

    /// 静默启动阶段不建窗口；第一次需要显示（快捷键、菜单栏、贴边）时才创建窗口和贴边控制器。
    private var mainWindowController: MainWindowController {
        if let existing = mainWindowControllerStorage {
            return existing
        }
        let controller = MainWindowController(viewModel: viewModel) { [weak self] in
            self?.showSettings()
        }
        controller.quickLookController = quickLookController
        controller.onHide = { [weak self] in
            self?.restorePreviousApp()
        }
        mainWindowControllerStorage = controller
        let docking = EdgeDockingController(panel: controller.panel)
        docking.start()
        edgeDockingController = docking
        return controller
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            "retentionDays": 1,
            "clipboardMonitorEnabled": true,
            "capsuleEnabled": true,
            "capsulePreview": false,
            "capsuleDuration": 1.5,
            "glassPreset": GlassPresetLibrary.defaultID,
            "appearanceTheme": AppearanceRuntime.Theme.system.rawValue,
            "reduceTransparency": AppearanceRuntime.ReduceTransparency.system.rawValue,
            "showScrollTopButton": true,
            "showDockIcon": false,
            "hideMenuBarIcon": false,
            "silentStart": false,
            "edgeDocking": false,
            "sequentialMode": false,
            "deduplicate": true,
            "moveToTopAfterPaste": true,
            "windowPinned": false,
            "accentColor": AccentTheme.blue.rawValue,
            "downloadMonitorEnabled": true,
            "downloadFolderPath": AppPaths.defaultDownloadFolderPath,
            "downloadRetentionDays": 7,
            "downloadRecursive": false,
            "downloadMoveAfterImport": false,
            "downloadMoveDestination": "",
            "autoFadeOnHover": false,
            "idleOpacity": 0.72,
            "sortNewestFirst": true,
            "showCopyGroup": true,
            "showDownloadGroup": true,
            "windowAboveFullScreen": false,
            "marqueeSelectionEnabled": true,
            "dragSuccessAnimation": true,
            "releaseThumbnailWhenIdle": true,
            "notchShelfEnabled": true,
            "notchShelfDebugLog": false
        ])

        // 外观要在任何窗口创建之前落一次，否则首个窗口会按系统默认外观画一遍再跳变
        AppearanceRuntime.apply()

        AppPaths.ensureDirectories()
        do {
            database = try ClipDatabase()
        } catch {
            presentFatalError(error.localizedDescription)
            return
        }

        imageStore = ImageStore()
        if let paths = try? database.allAssetPaths() {
            imageStore.cleanupOrphans(referencedPaths: paths)
        }
        viewModel = HistoryViewModel(database: database, imageStore: imageStore)
        viewModel.onActivate = { [weak self] item, plainText in
            self?.activate(item, plainText: plainText)
        }
        viewModel.onPasteSnippet = { [weak self] text in
            self?.pasteText(text)
        }
        viewModel.onShare = { [weak self] item in
            self?.share(item)
        }
        viewModel.onQuickLook = { [weak self] urls in
            self?.quickLookController.show(urls: urls)
        }
        viewModel.onCopyClips = { [weak self] items in
            self?.copyClips(items)
        }
        viewModel.onWarning = { [weak self] message in
            let payload = CapsulePayload(kind: .file, sourceApp: "OneBox", preview: message)
            self?.capsuleController.show(payload, duration: 2.2)
        }
        pasteboardService = PasteboardService(imageStore: imageStore)
        quickLookController = QuickLookController()

        capsuleController = CapsuleWindowController()

        finderBridge = FinderBridge(database: database, imageStore: imageStore, viewModel: viewModel) { [weak self] message in
            let payload = CapsulePayload(kind: .file, sourceApp: "OneBox", preview: message)
            self?.capsuleController.show(payload, duration: 2.2)
        }
        bridgeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(BridgeChannel.notificationName),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let request = BridgeChannel.request(from: notification.userInfo) else { return }
            Task { @MainActor in
                self?.finderBridge?.handle(request)
            }
        }
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
        monitor = ClipboardMonitor(imageStore: imageStore)
        monitor.onCapture = { [weak self] item in
            self?.handleCapturedItem(item)
        }
        if UserDefaults.standard.bool(forKey: "clipboardMonitorEnabled") {
            monitor.start()
        }

        downloadMonitor = DownloadMonitor()
        downloadMonitor.onReady = { [weak self] url in
            self?.handleReadyDownload(url)
        }
        downloadMonitor.start()

        retention = RetentionService(database: database, imageStore: imageStore)
        retention.onPurge = { [weak self] _ in
            self?.viewModel.reloadAll()
        }
        retention.onDownloadsPurged = { [weak self] _ in
            self?.viewModel.reloadAll()
        }
        retention.start()

        idleReleaseTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.releaseThumbnailCacheIfIdle()
            }
        }

        setupStatusItem()
        setupMainMenu()
        applyActivationPolicy()
        applyMenuBarVisibility()

        hotKeyManager = HotKeyManager()
        mainGlobalHotKeyMonitor = GlobalHotKeyMonitor()
        sequentialGlobalHotKeyMonitor = GlobalHotKeyMonitor()
        snippetsGlobalHotKeyMonitor = GlobalHotKeyMonitor()
        registerHotKeys()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.promptForHotKeyAccessibilityIfNeeded()
        }

        let notch = NotchShelfController()
        notchShelfController = notch
        notch.start()

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxSettingsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.applySettings()
            }
        }

        pinnedObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxWindowPinnedChanged,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let pinned = notification.object as? Bool else { return }
            Task { @MainActor in
                self?.mainWindowController.setPinned(pinned)
            }
        }

        hotKeyObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxHotKeyChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.registerHotKeys()
            }
        }

        downloadImportObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxImportExistingDownloads,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.downloadMonitor.importExistingFiles()
            }
        }

        openSettingsObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxOpenSettings,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.showSettings()
            }
        }

        showAboutObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxShowAboutSettings,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.showSettings()
            }
        }

        openSnippetsObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxOpenSnippets,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.showSnippets()
            }
        }

        dropImportObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxImportDroppedFiles,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let urls = notification.object as? [URL] else { return }
            Task { @MainActor in
                for url in urls {
                    self?.handleReadyDownload(url)
                }
            }
        }

        deleteDownloadFilesObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxDeleteSelectedDownloadFiles,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.confirmDeleteSelectedDownloadFiles()
            }
        }

        deleteDownloadFileObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxDeleteDownloadFile,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let item = notification.object as? DownloadItem else { return }
            Task { @MainActor in
                self?.confirmDeleteDownloadFile(item)
            }
        }

        importTieZObserver = NotificationCenter.default.addObserver(
            forName: .oneBoxImportTieZHistory,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.importTieZHistory()
            }
        }

        UpdateChecker.shared.startAutomaticChecks()

        if !UserDefaults.standard.bool(forKey: "silentStart") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.showMainWindow()
            }
        }
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let value = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: value) else { return }
        Task { @MainActor in
            self.finderBridge?.handle(url)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
        downloadMonitor?.stop()
        retention?.stop()
        // 退出前把两个窗口的尺寸写回去
        mainWindowControllerStorage?.panel.saveFrame(usingName: "OneBox.MainWindow")
        snippetsWindowController?.saveFrame()
        idleReleaseTimer?.invalidate()
        idleReleaseTimer = nil
        if let bridgeObserver {
            DistributedNotificationCenter.default().removeObserver(bridgeObserver)
        }
        edgeDockingController?.stop()
        notchShelfController?.stop()
        hotKeyManager?.unregisterAll()
        mainGlobalHotKeyMonitor?.stop()
        sequentialGlobalHotKeyMonitor?.stop()
        snippetsGlobalHotKeyMonitor?.stop()
        database?.close()
        if let settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
        if let pinnedObserver {
            NotificationCenter.default.removeObserver(pinnedObserver)
        }
        if let hotKeyObserver {
            NotificationCenter.default.removeObserver(hotKeyObserver)
        }
        if let downloadImportObserver {
            NotificationCenter.default.removeObserver(downloadImportObserver)
        }
        if let openSettingsObserver {
            NotificationCenter.default.removeObserver(openSettingsObserver)
        }
        if let showAboutObserver {
            NotificationCenter.default.removeObserver(showAboutObserver)
        }
        if let openSnippetsObserver {
            NotificationCenter.default.removeObserver(openSnippetsObserver)
        }
        if let dropImportObserver {
            NotificationCenter.default.removeObserver(dropImportObserver)
        }
        if let deleteDownloadFilesObserver {
            NotificationCenter.default.removeObserver(deleteDownloadFilesObserver)
        }
        if let deleteDownloadFileObserver {
            NotificationCenter.default.removeObserver(deleteDownloadFileObserver)
        }
        if let importTieZObserver {
            NotificationCenter.default.removeObserver(importTieZObserver)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshGlobalHotKeyMonitors()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "shippingbox.fill", accessibilityDescription: "OneBox")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "OneBox"
        }

        let menu = NSMenu()
        let showItem = NSMenuItem(title: "显示 OneBox", action: #selector(showFromMenu), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(settingsFromMenu), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())
        let clearItem = NSMenuItem(title: "清空全部记录", action: #selector(clearFromMenu), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)

        menu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "退出 OneBox", action: #selector(quitFromMenu), keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        statusItem = item
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "OneBox")
        appMenuItem.submenu = appMenu

        let aboutItem = NSMenuItem(
            title: "关于 OneBox",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = NSApp
        appMenu.addItem(aboutItem)

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(settingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem.separator())

        let hideItem = NSMenuItem(
            title: "隐藏 OneBox",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        hideItem.target = NSApp
        appMenu.addItem(hideItem)

        let hideOthersItem = NSMenuItem(
            title: "隐藏其他应用",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        hideOthersItem.target = NSApp
        appMenu.addItem(hideOthersItem)

        let showAllItem = NSMenuItem(
            title: "全部显示",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        showAllItem.target = NSApp
        appMenu.addItem(showAllItem)
        appMenu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "退出 OneBox",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        appMenu.addItem(quitItem)

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenuItem.submenu = windowMenu

        let showItem = NSMenuItem(title: "显示 OneBox", action: #selector(showFromMenu), keyEquivalent: "")
        showItem.target = self
        windowMenu.addItem(showItem)

        let hideWindowItem = NSMenuItem(
            title: "隐藏窗口",
            action: #selector(hideMainWindowFromMenu),
            keyEquivalent: "w"
        )
        hideWindowItem.target = self
        windowMenu.addItem(hideWindowItem)

        let minimizeItem = NSMenuItem(
            title: "隐藏窗口并回到原应用",
            action: #selector(hideMainWindowFromMenu),
            keyEquivalent: "m"
        )
        minimizeItem.target = self
        windowMenu.addItem(minimizeItem)

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenuItem.submenu = editMenu

        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(NSMenuItem.separator())

        let searchItem = NSMenuItem(
            title: "搜索",
            action: #selector(focusSearchFromMenu),
            keyEquivalent: "f"
        )
        searchItem.target = self
        editMenu.addItem(searchItem)

        NSApp.mainMenu = mainMenu
    }

    private func handleCapturedItem(_ item: ClipItem) {
        let saved: ClipItem
        do {
            saved = try database.upsert(
                item,
                deduplicate: UserDefaults.standard.object(forKey: "deduplicate") as? Bool ?? true
            )
        } catch {
            NSLog("OneBox capture error: \(error.localizedDescription)")
            return
        }
        if UserDefaults.standard.bool(forKey: "sequentialMode") {
            sequentialQueue.record(saved.id)
        }
        if saved.imagePath != nil || saved.rtfPath != nil || saved.textPath != nil,
           let paths = try? database.allAssetPaths() {
            imageStore.cleanupOrphans(referencedPaths: paths)
        }
        viewModel.reload()

        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "capsuleEnabled") else { return }
        let preview = defaults.bool(forKey: "capsulePreview") ? item.preview : item.sourceApp
        let payload = CapsulePayload(kind: item.kind, sourceApp: item.sourceApp, preview: preview)
        let duration = max(1.0, defaults.double(forKey: "capsuleDuration"))
        capsuleController.show(payload, duration: duration)
    }

    private func handleReadyDownload(_ url: URL) {
        let finalURL = moveDownloadIfNeeded(url)
        do {
            _ = try database.upsertDownload(fileURL: finalURL)
            viewModel.reloadAll()
        } catch {
            NSLog("OneBox download monitor error: \(error.localizedDescription)")
        }
    }

    private func moveDownloadIfNeeded(_ url: URL) -> URL {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "downloadMoveAfterImport") else { return url }
        let destination = defaults.string(forKey: "downloadMoveDestination") ?? ""
        guard !destination.isEmpty else { return url }
        let directory = URL(fileURLWithPath: destination, isDirectory: true)
        guard FileManager.default.fileExists(atPath: directory.path) else { return url }

        var target = directory.appendingPathComponent(url.lastPathComponent)
        if target.path == url.path { return url }
        if FileManager.default.fileExists(atPath: target.path) {
            let stem = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension
            let suffix = Int(Date().timeIntervalSince1970)
            let name = ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
            target = directory.appendingPathComponent(name)
        }
        do {
            try FileManager.default.moveItem(at: url, to: target)
            return target
        } catch {
            return url
        }
    }

    private func activate(_ item: ClipItem, plainText: Bool) {
        let hasAccessibility = AXIsProcessTrusted()
        pasteboardService.write(item, plainText: plainText)
        monitor.suppressNextPasteboardChange()

        let target = previousApp.flatMap { app in
            app.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : app
        }
        mainWindowController.hide()
        pasteboardService.paste(into: target)

        if !hasAccessibility {
            let payload = CapsulePayload(
                kind: item.kind,
                sourceApp: "OneBox",
                preview: "已复制，请按 ⌘V 粘贴"
            )
            capsuleController.show(payload, duration: 1.8)
        }

        if !hasAccessibility && !UserDefaults.standard.bool(forKey: "didPromptAccessibility") {
            UserDefaults.standard.set(true, forKey: "didPromptAccessibility")
            pasteboardService.requestAccessibilityIfNeeded()
        }
    }

    private func pasteText(_ text: String) {
        let item = ClipItem(
            id: 0,
            kind: .text,
            text: text,
            imagePath: nil,
            rtfPath: nil,
            filePaths: [],
            sourceApp: "OneBox",
            createdAt: Date(),
            isPinned: false,
            hash: "",
            useCount: 0
        )
        activate(item, plainText: false)
    }

    private func copyClips(_ items: [ClipItem]) {
        pasteboardService.write(items, plainText: false)
        monitor.suppressNextPasteboardChange()
    }

    private func pasteNextSequentialItem() {
        guard UserDefaults.standard.bool(forKey: "sequentialMode") else { return }
        guard let id = sequentialQueue.next(), let item = try? database.item(id: id) else {
            return
        }
        let target = mainWindowController.panel.isVisible
            ? previousApp
            : NSWorkspace.shared.frontmostApplication
        pasteboardService.write(item, plainText: false)
        monitor.suppressNextPasteboardChange()
        if mainWindowController.panel.isVisible {
            mainWindowController.hide()
        }
        pasteboardService.paste(into: target)
        try? database.touch(id: item.id)
        viewModel.reload()
    }

    private func share(_ item: ClipItem) {
        var items: [Any] = []
        switch item.kind {
        case .image:
            if let image = imageStore.loadImage(path: item.imagePath) { items = [image] }
        case .file:
            items = item.filePaths.map { URL(fileURLWithPath: $0) }
        case .richText:
            if let data = imageStore.data(path: item.rtfPath),
               let attributed = NSAttributedString(
                   rtf: data,
                   documentAttributes: nil
               ) {
                items = [attributed]
            } else {
                items = [item.text]
            }
        case .text, .url:
            items = [item.text]
        }
        SharePickerPresenter.show(items: items, in: mainWindowController.panel)
    }

    private func clearAllHistory() {
        viewModel.clearAll()
    }

    private func confirmDeleteSelectedDownloadFiles() {
        guard viewModel.mode == .downloads else { return }
        let items = viewModel.selectedDownloads
        guard !items.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "删除选中的源文件？"
        alert.informativeText = "将从磁盘永久删除 \(items.count) 个文件，并从 OneBox 列表移除，无法撤销。"
        alert.alertStyle = .critical
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "删除文件")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        for item in items {
            try? FileManager.default.removeItem(atPath: item.filePath)
            try? database.deleteDownload(id: item.id)
        }
        viewModel.reloadAll()
    }

    private func confirmDeleteDownloadFile(_ item: DownloadItem) {
        let alert = NSAlert()
        alert.messageText = "删除源文件？"
        alert.informativeText = "将永久删除“\(item.fileName)”，并从 OneBox 列表移除。"
        alert.alertStyle = .critical
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "删除文件")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        try? FileManager.default.removeItem(atPath: item.filePath)
        try? database.deleteDownload(id: item.id)
        viewModel.reloadAll()
    }

    private func importTieZHistory() {
        let alert = NSAlert()
        alert.messageText = "从 TieZ 导入历史？"
        alert.informativeText = "会把旧 TieZ 数据库中的剪贴历史导入 OneBox，图片附件会复制到 OneBox 目录。重复执行不会重复导入。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "开始导入")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            let count = try TieZImportService.importHistory(into: database, imageStore: imageStore)
            viewModel.reloadAll()
            let payload = CapsulePayload(
                kind: .text,
                sourceApp: "OneBox",
                preview: "已从 TieZ 导入 \(count) 条历史"
            )
            capsuleController.show(payload, duration: 2.2)
        } catch {
            let failure = NSAlert(error: error)
            failure.runModal()
        }
    }

    /// 后台闲置（没有任何可见窗口）时释放内存里的缩略图缓存；磁盘上的原图、rtf 文件不动。
    private func releaseThumbnailCacheIfIdle() {
        guard UserDefaults.standard.object(forKey: "releaseThumbnailWhenIdle") as? Bool ?? true else {
            return
        }
        let hasVisibleWindow = NSApp.windows.contains { $0.isVisible && $0.alphaValue > 0 }
        guard !hasVisibleWindow else { return }
        imageStore.clearThumbnailCache()
    }

    private func showMainWindow() {
        capturePreviousApp()
        let controller = mainWindowController
        edgeDockingController?.restoreIfDocked()
        if !controller.panel.isVisible {
            retention.purgeExpired()
        }
        controller.show()
    }

    private func toggleMainWindow() {
        if edgeDockingController?.isDocked == true {
            showMainWindow()
            return
        }
        if mainWindowController.panel.isVisible && mainWindowController.panel.isKeyWindow {
            mainWindowController.hide()
        } else {
            showMainWindow()
        }
    }

    private func capturePreviousApp() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return
        }
        previousApp = app
    }

    private func restorePreviousApp() {
        guard let previousApp,
              previousApp.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return
        }
        previousApp.activate(options: [.activateIgnoringOtherApps])
    }

    private func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                onClearAll: { [weak self] in
                    self?.clearAllHistory()
                },
                onClearShelf: { [weak self] in
                    self?.notchShelfController?.clearShelf()
                },
                shelfStore: notchShelfController?.store
            )
        }
        settingsWindowController?.show()
    }

    private func showSnippets() {
        if snippetsWindowController == nil {
            snippetsWindowController = SnippetsWindowController(viewModel: viewModel)
        }
        snippetsWindowController?.show()
    }

    private func applySettings() {
        retention.purgeExpired()
        downloadMonitor.reloadConfiguration()
        if UserDefaults.standard.bool(forKey: "clipboardMonitorEnabled") {
            if !monitor.isRunning { monitor.start() }
        } else {
            monitor.stop()
        }
        viewModel.reloadAll()
        if !UserDefaults.standard.bool(forKey: "sequentialMode") {
            sequentialQueue.reset()
        }
        applyActivationPolicy()
        applyMenuBarVisibility()
        // 窗口还没创建过就保持懒创建，避免改设置时把主窗口建出来
        mainWindowControllerStorage?.applyWindowLevel()
        notchShelfController?.applyEnabledState()
        NotificationCenter.default.post(name: .oneBoxHoverChanged, object: true)
    }

    private func applyActivationPolicy() {
        let showDock = UserDefaults.standard.bool(forKey: "showDockIcon")
        NSApp.setActivationPolicy(showDock ? .regular : .accessory)
    }

    private func applyMenuBarVisibility() {
        statusItem?.isVisible = !UserDefaults.standard.bool(forKey: "hideMenuBarIcon")
    }

    private func registerHotKeys() {
        let main = HotKeySpec.main
        let sequential = HotKeySpec.sequential
        hotKeyManager.unregisterAll()
        let mainOK = hotKeyManager.register(
            id: 1,
            keyCode: main.keyCode,
            modifiers: main.modifiers
        ) { [weak self] in
            self?.triggerMainHotKey()
        }
        let sequentialOK = hotKeyManager.register(
            id: 2,
            keyCode: sequential.keyCode,
            modifiers: sequential.modifiers
        ) { [weak self] in
            self?.triggerSequentialHotKey()
        }
        let snippets = HotKeySpec.snippets
        let snippetsOK = hotKeyManager.register(
            id: 3,
            keyCode: snippets.keyCode,
            modifiers: snippets.modifiers
        ) { [weak self] in
            self?.triggerSnippetsHotKey()
        }
        mainGlobalHotKeyMonitor.start(spec: main) { [weak self] in
            self?.triggerMainHotKey()
        }
        sequentialGlobalHotKeyMonitor.start(spec: sequential) { [weak self] in
            self?.triggerSequentialHotKey()
        }
        snippetsGlobalHotKeyMonitor.start(spec: snippets) { [weak self] in
            self?.triggerSnippetsHotKey()
        }
        if !mainOK || !sequentialOK || !snippetsOK {
            let failed = !mainOK ? main.display : (!sequentialOK ? sequential.display : snippets.display)
            showHotKeyConflictAlert(failed)
        }
    }

    private func refreshGlobalHotKeyMonitors() {
        guard mainGlobalHotKeyMonitor != nil,
              sequentialGlobalHotKeyMonitor != nil,
              snippetsGlobalHotKeyMonitor != nil else {
            return
        }
        mainGlobalHotKeyMonitor.start(spec: HotKeySpec.main) { [weak self] in
            self?.triggerMainHotKey()
        }
        sequentialGlobalHotKeyMonitor.start(spec: HotKeySpec.sequential) { [weak self] in
            self?.triggerSequentialHotKey()
        }
        snippetsGlobalHotKeyMonitor.start(spec: HotKeySpec.snippets) { [weak self] in
            self?.triggerSnippetsHotKey()
        }
    }

    private func triggerMainHotKey() {
        let now = Date()
        guard now.timeIntervalSince(lastMainHotKeyAt) > 0.25 else { return }
        lastMainHotKeyAt = now
        toggleMainWindow()
    }

    private func triggerSequentialHotKey() {
        let now = Date()
        guard now.timeIntervalSince(lastSequentialHotKeyAt) > 0.25 else { return }
        lastSequentialHotKeyAt = now
        pasteNextSequentialItem()
    }

    private func triggerSnippetsHotKey() {
        let now = Date()
        guard now.timeIntervalSince(lastSnippetsHotKeyAt) > 0.25 else { return }
        lastSnippetsHotKeyAt = now
        // 再按一次快捷键：已在前台就收起
        if let controller = snippetsWindowController, controller.isVisible, controller.isKey {
            controller.hide()
            restorePreviousApp()
            return
        }
        capturePreviousApp()
        showSnippets()
    }

    private func promptForHotKeyAccessibilityIfNeeded() {
        guard !AXIsProcessTrusted(), !didShowAccessibilityAlert else { return }
        didShowAccessibilityAlert = true
        let alert = NSAlert()
        alert.messageText = "需要辅助功能权限"
        alert.informativeText = "OneBox 的全局快捷键兜底需要辅助功能权限。请在“系统设置 → 隐私与安全性 → 辅助功能”中勾选 OneBox，然后退出并重新打开 OneBox。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            pasteboardService.requestAccessibilityIfNeeded()
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }


    private func showHotKeyConflictAlert(_ display: String) {
        let alert = NSAlert()
        alert.messageText = "\(display) 快捷键不可用"
        alert.informativeText = "它可能已被其他应用占用，请换一个组合键。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "知道了")
        alert.runModal()
    }

    private func presentFatalError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "OneBox 无法启动"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.addButton(withTitle: "退出")
        alert.runModal()
        NSApp.terminate(nil)
    }

    @objc private func showFromMenu() {
        showMainWindow()
    }

    @objc private func hideMainWindowFromMenu() {
        mainWindowController.hide()
    }

    @objc private func focusSearchFromMenu() {
        if !mainWindowController.panel.isVisible {
            showMainWindow()
        }
        NotificationCenter.default.post(name: .oneBoxFocusSearch, object: nil)
    }

    @objc private func settingsFromMenu() {
        showSettings()
    }

    @objc private func clearFromMenu() {
        let alert = NSAlert()
        alert.messageText = "清空全部记录？"
        alert.informativeText = "这会删除 OneBox 中保存的全部剪贴板历史，无法撤销。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "清空")
        if alert.runModal() == .alertSecondButtonReturn {
            clearAllHistory()
        }
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }
}
