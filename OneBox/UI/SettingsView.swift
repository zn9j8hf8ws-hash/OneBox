import AppKit
import SwiftUI

/// 设置窗口的左侧分页
enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case appearance
    case clipboard
    case snippets
    case downloads
    case notchShelf
    case finder
    case dataPermissions
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "常规"
        case .appearance: return "外观"
        case .clipboard: return "剪贴板"
        case .snippets: return "常用语"
        case .downloads: return "下载"
        case .notchShelf: return "刘海暂存架"
        case .finder: return "访达右键扩展"
        case .dataPermissions: return "数据与权限"
        case .about: return "关于"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .clipboard: return "doc.on.clipboard"
        case .snippets: return "text.bubble"
        case .downloads: return "arrow.down.circle"
        case .notchShelf: return "tray.and.arrow.down"
        case .finder: return "folder"
        case .dataPermissions: return "lock.shield"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    let onClearAll: () -> Void
    let onClearShelf: () -> Void
    let onClose: () -> Void
    let shelfStore: NotchShelfStore?

    // 现有设置项（键名保持不变）
    @AppStorage("retentionDays") private var retentionDays = 1
    @AppStorage("clipboardMonitorEnabled") private var clipboardMonitorEnabled = true
    @AppStorage("capsuleEnabled") private var capsuleEnabled = true
    @AppStorage("capsulePreview") private var capsulePreview = false
    @AppStorage("capsuleDuration") private var capsuleDuration = 1.5
    @AppStorage("glassPreset") private var glassPresetID = GlassPresetLibrary.defaultID
    @AppStorage("showScrollTopButton") private var showScrollTopButton = true
    @AppStorage("showDockIcon") private var showDockIcon = false
    @AppStorage("hideMenuBarIcon") private var hideMenuBarIcon = false
    @AppStorage("silentStart") private var silentStart = false
    @AppStorage("edgeDocking") private var edgeDocking = false
    @AppStorage("sequentialMode") private var sequentialMode = false
    @AppStorage("deduplicate") private var deduplicate = true
    @AppStorage("moveToTopAfterPaste") private var moveToTopAfterPaste = true
    @AppStorage("appearanceTheme") private var appearanceTheme = AppearanceRuntime.Theme.system.rawValue
    @AppStorage("reduceTransparency") private var reduceTransparency = AppearanceRuntime.ReduceTransparency.system.rawValue
    @AppStorage("accentColor") private var accentColor = AccentTheme.blue.rawValue
    @AppStorage("notchShelfEnabled") private var notchShelfEnabled = true
    @AppStorage("notchShelfDebugLog") private var notchShelfDebugLog = false
    @AppStorage("downloadMonitorEnabled") private var downloadMonitorEnabled = true
    @AppStorage("downloadFolderPath") private var downloadFolderPath = AppPaths.defaultDownloadFolderPath
    @AppStorage("downloadRetentionDays") private var downloadRetentionDays = 7
    @AppStorage("downloadRecursive") private var downloadRecursive = false
    @AppStorage("downloadMoveAfterImport") private var downloadMoveAfterImport = false
    @AppStorage("downloadMoveDestination") private var downloadMoveDestination = ""
    @AppStorage("autoFadeOnHover") private var autoFadeOnHover = false
    @AppStorage("idleOpacity") private var idleOpacity = 0.72
    @AppStorage("sortNewestFirst") private var sortNewestFirst = true
    @AppStorage("showCopyGroup") private var showCopyGroup = true
    @AppStorage("showDownloadGroup") private var showDownloadGroup = true
    @AppStorage("windowAboveFullScreen") private var windowAboveFullScreen = false
    @AppStorage("marqueeSelectionEnabled") private var marqueeSelectionEnabled = true
    @AppStorage("dragSuccessAnimation") private var dragSuccessAnimation = true
    @AppStorage("releaseThumbnailWhenIdle") private var releaseThumbnailWhenIdle = true

    // 刘海暂存架新增设置
    @AppStorage("notchShelfAutoCollapseEnabled") private var notchShelfAutoCollapseEnabled = true
    @AppStorage("notchShelfAnimation") private var notchShelfAnimation = NotchShelfAnimationStyle.slime.rawValue
    @AppStorage("notchShelfCollapseDelay") private var notchShelfCollapseDelay = 0.6

    // 全软件自适应玻璃开关
    @AppStorage(AdaptiveGlassSetting.defaultsKey) private var adaptiveGlassEnabled = false

    @ObservedObject private var updateChecker = UpdateChecker.shared

    @State private var page: SettingsPage = .general
    @State private var launchAtLogin = LaunchAtLoginService.isEnabled
    @State private var confirmClear = false
    @State private var confirmClearShelf = false
    @State private var mainHotKeyDisplay = HotKeySpec.main.display
    @State private var sequentialHotKeyDisplay = HotKeySpec.sequential.display
    @State private var snippetsHotKeyDisplay = HotKeySpec.snippets.display
    @State private var menuPreferences = FinderMenuPreferences.load()
    @State private var extensionStatus = FinderExtensionStatus.current()
    @State private var hasScreenRecording = AdaptiveGlassSetting.hasScreenRecordingPermission
    @State private var adaptiveActive = AdaptiveGlassSetting.isActive
    /// 当前系统 / 应用主题是否为深色；设置窗取反色：浅色模式黑底白字，深色模式白底黑字
    @State private var systemDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua

    /// 无边框窗没有交通灯，标题和关闭自己画
    private var settingsHeader: some View {
        HStack(spacing: 8) {
            Text("设置")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.textStrong)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(AppTheme.textMuted)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(AppTheme.chipFill))
            }
            .buttonStyle(.plain)
            .help("关闭")
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(WindowDragHandle())
    }

    private var currentGlassPreset: GlassPreset {
        GlassPresetLibrary.preset(id: glassPresetID)
    }

    /// 设置窗固定使用「反色」：浅色模式黑底白字（深色控件），深色模式白底黑字（浅色控件）
    private var settingsUsesDark: Bool { !systemDark }

    var body: some View {
        ZStack {
            (settingsUsesDark ? Color.black : Color.white)

            VStack(spacing: 0) {
                settingsHeader
                HStack(spacing: 0) {
                    sidebar
                    Rectangle()
                        .fill(AppTheme.hairlineSoft)
                        .frame(width: 1)
                    pageContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .environment(\.colorScheme, settingsUsesDark ? .dark : .light)
        .background(SettingsInvertedAppearanceSync(settingsUsesDark: settingsUsesDark) {
            refreshSystemDark()
        })
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppTheme.windowOutline, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .frame(minWidth: 640, minHeight: 460)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .disableFocusEffects()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshAdaptiveState()
            refreshSystemDark()
        }
        .onReceive(NotificationCenter.default.publisher(for: .oneBoxSettingsChanged)) { _ in
            refreshAdaptiveState()
        }
        .onChange(of: retentionDays) { _ in notifySettingsChanged() }
        .onChange(of: clipboardMonitorEnabled) { _ in notifySettingsChanged() }
        .onChange(of: capsuleEnabled) { _ in notifySettingsChanged() }
        .onChange(of: capsulePreview) { _ in notifySettingsChanged() }
        .onChange(of: capsuleDuration) { _ in notifySettingsChanged() }
        .onChange(of: glassPresetID) { _ in notifySettingsChanged() }
        .onChange(of: showScrollTopButton) { _ in notifySettingsChanged() }
        .onChange(of: showDockIcon) { _ in notifySettingsChanged() }
        .onChange(of: hideMenuBarIcon) { _ in notifySettingsChanged() }
        .onChange(of: silentStart) { _ in notifySettingsChanged() }
        .onChange(of: edgeDocking) { _ in notifySettingsChanged() }
        .onChange(of: sequentialMode) { _ in notifySettingsChanged() }
        .onChange(of: deduplicate) { _ in notifySettingsChanged() }
        .onChange(of: moveToTopAfterPaste) { _ in notifySettingsChanged() }
        .onChange(of: accentColor) { _ in notifySettingsChanged() }
        .onChange(of: notchShelfEnabled) { _ in notifySettingsChanged() }
        .onChange(of: downloadMonitorEnabled) { _ in notifySettingsChanged() }
        .onChange(of: downloadFolderPath) { _ in notifySettingsChanged() }
        .onChange(of: downloadRetentionDays) { _ in notifySettingsChanged() }
        .onChange(of: downloadRecursive) { _ in notifySettingsChanged() }
        .onChange(of: downloadMoveAfterImport) { _ in notifySettingsChanged() }
        .onChange(of: downloadMoveDestination) { _ in notifySettingsChanged() }
        .onChange(of: autoFadeOnHover) { _ in notifySettingsChanged() }
        .onChange(of: idleOpacity) { _ in notifySettingsChanged() }
        .onChange(of: sortNewestFirst) { _ in notifySettingsChanged() }
        .onChange(of: showCopyGroup) { _ in notifySettingsChanged() }
        .onChange(of: showDownloadGroup) { _ in notifySettingsChanged() }
        .onChange(of: windowAboveFullScreen) { _ in notifySettingsChanged() }
        .onChange(of: marqueeSelectionEnabled) { _ in notifySettingsChanged() }
        .onChange(of: dragSuccessAnimation) { _ in notifySettingsChanged() }
        .onChange(of: releaseThumbnailWhenIdle) { _ in notifySettingsChanged() }
        .onChange(of: menuPreferences) { value in
            value.save()
        }
        .onAppear {
            extensionStatus = FinderExtensionStatus.current()
            refreshAdaptiveState()
            refreshSystemDark()
            if updateChecker.consumePendingAboutRequest() {
                page = .about
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .oneBoxShowAboutSettings)) { _ in
            page = .about
        }
        .alert("清空全部记录？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { onClearAll() }
        } message: {
            Text("这会删除 OneBox 中保存的全部剪贴板历史，无法撤销。")
        }
        .alert("清空暂存架？", isPresented: $confirmClearShelf) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { onClearShelf() }
        } message: {
            Text("会移除暂存架上的所有项目，并删除 OneBox 自己暂存的图片副本；外部原文件不会动。")
        }
    }

    private var currentAnimationSummary: String {
        let style = NotchShelfAnimationStyle(rawValue: notchShelfAnimation) ?? .slime
        return style.summary + " 改完下次展开生效。"
    }

    private func refreshAdaptiveState() {
        hasScreenRecording = AdaptiveGlassSetting.hasScreenRecordingPermission
        adaptiveActive = AdaptiveGlassSetting.isActive
    }

    private func refreshSystemDark() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if systemDark != dark { systemDark = dark }
    }

    // MARK: - 侧边栏

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPage.allCases) { item in
                Button {
                    page = item
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.icon)
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 18)
                        Text(item.title)
                            .font(.system(size: 12.5, weight: page == item ? .semibold : .regular))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .foregroundStyle(page == item ? AppTheme.textStrong : AppTheme.textBody)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(page == item ? AppTheme.chipFillStrong : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 162)
    }

    // MARK: - 右侧页面

    @ViewBuilder
    private var pageContent: some View {
        switch page {
        case .general: generalPage
        case .appearance: appearancePage
        case .clipboard: clipboardPage
        case .snippets: snippetsPage
        case .downloads: downloadsPage
        case .notchShelf: notchShelfPage
        case .finder: finderPage
        case .dataPermissions: dataPermissionsPage
        case .about: aboutPage
        }
    }

    private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form {
            content()
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .tint(AccentTheme(rawValue: accentColor)?.color ?? .accentColor)
    }

    // MARK: 常规

    private var generalPage: some View {
        form {
            Section("通用") {
                Toggle("在 Dock 中显示 OneBox", isOn: $showDockIcon)
                Toggle("隐藏菜单栏图标", isOn: $hideMenuBarIcon)
                Toggle("开机自启动", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { value in
                        try? LaunchAtLoginService.setEnabled(value)
                    }
                Toggle("静默启动", isOn: $silentStart)
                Toggle("贴边自动收纳", isOn: $edgeDocking)
            }
            Section("快捷键") {
                HStack {
                    Text("显示 OneBox")
                    Spacer()
                    HotKeyRecorderButton(display: mainHotKeyDisplay) { spec in
                        spec.save(prefix: "mainHotKey")
                        mainHotKeyDisplay = spec.display
                        NotificationCenter.default.post(name: .oneBoxHotKeyChanged, object: nil)
                    }
                }
            }
        }
    }

    // MARK: 外观

    private var appearancePage: some View {
        form {
            Section("外观") {
                Picker("主题", selection: $appearanceTheme) {
                    ForEach(AppearanceRuntime.Theme.allCases) { theme in
                        Text(theme.title).tag(theme.rawValue)
                    }
                }
                .onChange(of: appearanceTheme) { _ in
                    AppearanceRuntime.apply()
                    refreshSystemDark()
                }

                Picker("减弱透明", selection: $reduceTransparency) {
                    ForEach(AppearanceRuntime.ReduceTransparency.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .onChange(of: reduceTransparency) { _ in AppearanceRuntime.apply() }

                Picker("强调色", selection: $accentColor) {
                    ForEach(AccentTheme.allCases) { theme in
                        Text(theme.title).tag(theme.rawValue)
                    }
                }
                Toggle("鼠标离开时降低透明度", isOn: $autoFadeOnHover)
                if autoFadeOnHover {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("离开透明度")
                            Spacer()
                            Text("\(Int(idleOpacity * 100))%")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $idleOpacity, in: 0.25...0.95)
                    }
                }
            }

            Section("玻璃预设") {
                HStack(spacing: 6) {
                    ForEach(GlassPresetLibrary.all) { preset in
                        Button {
                            glassPresetID = preset.id
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(preset.fill)
                                    .frame(width: 10, height: 10)
                                    .overlay(Circle().stroke(AppTheme.hairline, lineWidth: 0.5))
                                Text(preset.name)
                                    .font(.system(size: 11))
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(glassPresetID == preset.id ? AppTheme.chipFillStrong : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
                Text(currentGlassPreset.useCase)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("按真实背景调玻璃深浅") {
                Toggle("按真实背景自动调玻璃深浅", isOn: $adaptiveGlassEnabled)
                    .onChange(of: adaptiveGlassEnabled) { value in
                        if value {
                            _ = AdaptiveGlassSetting.requestPermissionIfNeeded()
                        }
                        refreshAdaptiveState()
                        notifySettingsChanged()
                    }
                if adaptiveGlassEnabled && !hasScreenRecording {
                    HStack(alignment: .firstTextBaseline) {
                        Text("需要「屏幕录制」权限；未授权时先继续使用上面的预设玻璃。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("去授权") {
                            AdaptiveGlassSetting.openScreenRecordingSettings()
                        }
                    }
                } else {
                    Text("作用于复制提示胶囊、常用语窗口和设置窗口，按窗口背后画面自动切换深底白字 / 浅底黑字。截图只在内存里做模糊底色，不存盘、不外传。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: 剪贴板

    private var clipboardPage: some View {
        form {
            Section("剪贴板") {
                Toggle("启用剪贴监听", isOn: $clipboardMonitorEnabled)
                Picker("保存时长", selection: $retentionDays) {
                    Text("1 天").tag(1)
                    Text("3 天").tag(3)
                    Text("7 天").tag(7)
                    Text("15 天").tag(15)
                }
                Toggle("复制提示胶囊", isOn: $capsuleEnabled)
                Toggle("显示内容预览", isOn: $capsulePreview)
                Picker("胶囊停留时间", selection: $capsuleDuration) {
                    Text("1 秒").tag(1.0)
                    Text("1.5 秒").tag(1.5)
                    Text("2 秒").tag(2.0)
                    Text("3 秒").tag(3.0)
                }
                Toggle("顺序粘贴模式", isOn: $sequentialMode)
                HStack {
                    Text("顺序粘贴快捷键")
                    Spacer()
                    HotKeyRecorderButton(display: sequentialHotKeyDisplay) { spec in
                        spec.save(prefix: "sequentialHotKey")
                        sequentialHotKeyDisplay = spec.display
                        NotificationCenter.default.post(name: .oneBoxHotKeyChanged, object: nil)
                    }
                }
                Toggle("重复内容合并", isOn: $deduplicate)
                Toggle("粘贴后置顶第一条", isOn: $moveToTopAfterPaste)
            }
            Section("窗口与列表") {
                Picker("排序方式", selection: $sortNewestFirst) {
                    Text("最新在前").tag(true)
                    Text("最旧在前").tag(false)
                }
                Toggle("显示复制分组", isOn: $showCopyGroup)
                Toggle("显示下载分组", isOn: $showDownloadGroup)
                Toggle("窗口高于全屏应用", isOn: $windowAboveFullScreen)
                Toggle("启用鼠标框选", isOn: $marqueeSelectionEnabled)
                Toggle("拖拽成功弹性动画", isOn: $dragSuccessAnimation)
                Toggle("后台闲置释放图片缓存", isOn: $releaseThumbnailWhenIdle)
                Toggle("显示回到顶部按钮", isOn: $showScrollTopButton)
            }
        }
    }

    // MARK: 常用语

    private var snippetsPage: some View {
        form {
            Section("常用语") {
                HStack {
                    Text("常用语快捷键")
                    Spacer()
                    HotKeyRecorderButton(display: snippetsHotKeyDisplay) { spec in
                        spec.save(prefix: "snippetsHotKey")
                        snippetsHotKeyDisplay = spec.display
                        NotificationCenter.default.post(name: .oneBoxHotKeyChanged, object: nil)
                    }
                }
                Text("按下快捷键打开常用语窗口，搜索后按回车粘贴第一条；常用语只保存在本机。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 下载

    private var downloadsPage: some View {
        form {
            Section("下载监控") {
                Toggle("监控下载文件夹", isOn: $downloadMonitorEnabled)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("监控文件夹")
                        Spacer()
                        Button("选择…") { chooseDownloadFolder() }
                    }
                    Text(downloadFolderPath)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Picker("下载记录保存", selection: $downloadRetentionDays) {
                    Text("3 天").tag(3)
                    Text("7 天").tag(7)
                    Text("15 天").tag(15)
                    Text("30 天").tag(30)
                }
                Toggle("递归监听子文件夹", isOn: $downloadRecursive)
                Toggle("入库后自动移动文件", isOn: $downloadMoveAfterImport)
                if downloadMoveAfterImport {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("移动目标文件夹")
                            Spacer()
                            Button("选择…") { chooseDownloadDestination() }
                        }
                        Text(downloadMoveDestination.isEmpty ? "尚未选择" : downloadMoveDestination)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Text("只记录启用监控后新出现并写入稳定的文件；清空下载列表不会删除磁盘文件。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 刘海暂存架

    private var notchShelfPage: some View {
        form {
            Section("刘海暂存架") {
                Toggle("启用刘海暂存架", isOn: $notchShelfEnabled)
                Text("把文件、图片、文字或链接拖到屏幕顶部的刘海上即可暂存，切换到别的应用后再从暂存架拖出来。\n点击刘海可手动展开；按 Esc、鼠标移开或点击外面都能收起。外部原文件只记路径，不复制也不删除。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("展开 / 收起动效", selection: $notchShelfAnimation) {
                    ForEach(NotchShelfAnimationStyle.allCases) { style in
                        Text(style.displayName).tag(style.rawValue)
                    }
                }
                Text(currentAnimationSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("收起行为") {
                Toggle("鼠标离开后自动收起", isOn: $notchShelfAutoCollapseEnabled)
                if notchShelfAutoCollapseEnabled {
                    Picker("收起延时", selection: $notchShelfCollapseDelay) {
                        Text("0.3 秒").tag(0.3)
                        Text("0.6 秒").tag(0.6)
                        Text("1.0 秒").tag(1.0)
                        Text("1.5 秒").tag(1.5)
                    }
                }
                Text("点击刘海外部和按 Esc 始终会立即收起。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Section("容量与清理") {
                if let shelfStore {
                    ShelfCapacityView(store: shelfStore)
                }
                Text("上限：\(NotchShelfStore.maxItems) 项 / 总计 2GB / 单文件 1GB；外部原文件只记路径，不占暂存空间。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                HStack {
                    Button("清空暂存架") {
                        confirmClearShelf = true
                    }
                    .disabled((shelfStore?.items.isEmpty ?? true))
                    Spacer()
                    Button("打开暂存文件夹") {
                        NSWorkspace.shared.open(AppPaths.notchShelfDirectory)
                    }
                }
            }

            Section("调试") {
                Toggle("记录拖拽调试日志", isOn: $notchShelfDebugLog)
                Button("导出调试日志…") {
                    exportNotchDebugLog()
                }
                Text("调试日志只记录事件类型、坐标和数据类型名称，不记录内容正文与私人路径。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 访达右键扩展

    private var finderPage: some View {
        form {
            Section("访达扩展") {
                HStack {
                    Text("右键菜单状态")
                    Spacer()
                    Text(extensionStatusText)
                        .font(.system(size: 11))
                        .foregroundStyle(extensionStatus == .enabled ? Color.green : Color.orange)
                    if extensionStatus != .enabled {
                        Button("去开启") { FinderExtensionStatus.openExtensionSettings() }
                    }
                }
                Toggle("显示「新建」", isOn: $menuPreferences.showNew)
                Toggle("新建表格.xlsx", isOn: $menuPreferences.newSpreadsheet)
                    .padding(.leading, 12)
                    .disabled(!menuPreferences.showNew)
                Toggle("新建文档.docx", isOn: $menuPreferences.newDocument)
                    .padding(.leading, 12)
                    .disabled(!menuPreferences.showNew)
                Toggle("新建文本.txt", isOn: $menuPreferences.newText)
                    .padding(.leading, 12)
                    .disabled(!menuPreferences.showNew)
                Toggle("新建Markdown.md", isOn: $menuPreferences.newMarkdown)
                    .padding(.leading, 12)
                    .disabled(!menuPreferences.showNew)
                Toggle("复制文件名", isOn: $menuPreferences.showCopyName)
                Toggle("复制完整路径", isOn: $menuPreferences.showCopyPath)
                Toggle("批量打印", isOn: $menuPreferences.showPrint)
                Toggle("打印前先确认", isOn: Binding(
                    get: { !UserDefaults.standard.bool(forKey: "printSkipConfirm") },
                    set: { UserDefaults.standard.set(!$0, forKey: "printSkipConfirm") }
                ))
                Toggle("存入 OneBox", isOn: $menuPreferences.showStore)
                Text("右键菜单项在 Finder 里即时生效。首次往桌面新建文件时，系统会询问一次文件访问权限。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 数据与权限

    private var dataPermissionsPage: some View {
        form {
            Section("数据") {
                Button("清空全部记录", role: .destructive) {
                    confirmClear = true
                }
                Text("所有记录只保存在本机。置顶记录不会被自动清理。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Section("权限") {
                HStack {
                    Text("辅助功能权限")
                    Spacer()
                    Button("打开设置") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Text("用于全局快捷键兜底和自动粘贴。修改后退出并重新打开 OneBox。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 关于

    private var aboutPage: some View {
        form {
            Section("关于 OneBox") {
                HStack {
                    Text("应用名称")
                    Spacer()
                    Text("OneBox")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("版本")
                    Spacer()
                    Text(appVersionText)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("GitHub")
                    Spacer()
                    Button("打开仓库") {
                        if let url = URL(string: "https://github.com/zn9j8hf8ws-hash/OneBox") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            Section("软件更新") {
                softwareUpdateSection
            }
        }
    }

    // MARK: 软件更新

    private var softwareUpdateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("检查更新")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("检查 GitHub 是否有新版本")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    updateChecker.checkManually()
                } label: {
                    if updateChecker.phase == .checking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("检查更新")
                    }
                }
                .disabled(updateChecker.isBusy || updateChecker.isReadyToInstall)
            }
            HStack {
                Text("当前版本 V\(updateChecker.currentVersion)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.12), in: Capsule())
                Spacer()
                Text(updateConnectionLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(updateConnectionColor)
            }
            Text(updateLastCheckLabel)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            updateResultCard
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var updateLastCheckLabel: String {
        if let date = updateChecker.lastCheckDateText {
            return "上次检查：\(date)"
        }
        return "尚未检查"
    }

    private var updateConnectionLabel: String {
        if updateChecker.phase == .checking { return "检查中" }
        switch updateChecker.lastCheckSucceeded {
        case .some(true): return "已连接"
        case .some(false): return "连接失败"
        case .none: return "未检查"
        }
    }

    private var updateConnectionColor: Color {
        switch updateChecker.lastCheckSucceeded {
        case .some(true): return .green
        case .some(false): return .red
        case .none: return .gray
        }
    }

    private func updateBadge(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func updateCardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            AppTheme.chipFill,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }

    @ViewBuilder
    private var updateResultCard: some View {
        switch updateChecker.phase {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在检查 GitHub 更新…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        case .upToDate:
            updateCardContainer {
                updateBadge("没有更新", color: .green)
                Text("当前已是最新版")
                    .font(.system(size: 14, weight: .semibold))
                Text("当前版本 V\(updateChecker.currentVersion)，暂时不需要更新。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        case .available(let release):
            updateCardContainer {
                updateBadge("发现新版本", color: .blue)
                Text("发现 V\(release.version)")
                    .font(.system(size: 15, weight: .semibold))
                let notes = UpdateChecker.plainReleaseNotes(release.notes)
                if notes.isEmpty {
                    Text("发现新版本，可下载并更新。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text(notes)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if release.downloadURL == nil {
                    Button {
                        updateChecker.openReleasePage()
                    } label: {
                        Text("打开发布页").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        updateChecker.downloadUpdate()
                    } label: {
                        Text("立即下载更新").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        case .downloading(let release, let progress):
            updateCardContainer {
                updateBadge("正在下载", color: .accentColor)
                Text("正在下载更新 V\(release.version)")
                    .font(.system(size: 14, weight: .semibold))
                let clamped = min(max(progress, 0), 1)
                ProgressView(value: clamped)
                    .progressViewStyle(.linear)
                HStack {
                    Text("\(Int(clamped * 100))%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    Spacer()
                    Text(updateChecker.downloadSizeText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        case .preparing:
            updateCardContainer {
                updateBadge("下载完成", color: .green)
                Text("正在准备更新…")
                    .font(.system(size: 14, weight: .semibold))
                ProgressView(value: 1)
                    .progressViewStyle(.linear)
                HStack {
                    Text("100%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    Spacer()
                    Text("正在校验并解压安装包…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        case .ready(let release):
            updateCardContainer {
                updateBadge("下载完成", color: .green)
                Text("可以更新到 V\(release.version)")
                    .font(.system(size: 14, weight: .semibold))
                ProgressView(value: 1)
                    .progressViewStyle(.linear)
                HStack {
                    Text("100%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    Spacer()
                    Text(updateChecker.downloadSizeText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Button {
                    updateChecker.installAndRestart()
                } label: {
                    Text("更新并重启").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        case .installing:
            updateCardContainer {
                updateBadge("正在更新", color: .accentColor)
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在安装更新并重启…")
                        .font(.system(size: 12.5, weight: .medium))
                }
            }
        case .failed(let message):
            updateCardContainer {
                updateBadge("更新失败", color: .red)
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    if updateChecker.latestRelease?.downloadURL != nil {
                        Button("重新下载") { updateChecker.downloadUpdate() }
                    }
                    Button("选择已下载的安装包…") { updateChecker.chooseLocalUpdateArchive() }
                    Spacer()
                    Button("打开 GitHub 发布页") { updateChecker.openReleasePage() }
                        .buttonStyle(.link)
                }
                .controlSize(.small)
            }
        }
    }

    private var appVersionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    private var extensionStatusText: String {
        switch extensionStatus {
        case .enabled: return "已启用"
        case .disabled: return "未启用"
        case .missing: return "未安装"
        }
    }

    private func notifySettingsChanged() {
        NotificationCenter.default.post(name: .oneBoxSettingsChanged, object: nil)
    }

    private func exportNotchDebugLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "OneBox-notch-debug.log"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            _ = NotchDebugLog.shared.export(to: url)
        }
    }

    private func chooseDownloadFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: downloadFolderPath)
        if panel.runModal() == .OK, let url = panel.url {
            downloadFolderPath = url.path
        }
    }

    private func chooseDownloadDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if !downloadMoveDestination.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: downloadMoveDestination)
        }
        if panel.runModal() == .OK, let url = panel.url {
            downloadMoveDestination = url.path
        }
    }
}

/// 暂存架容量信息：条数 + 自己暂存目录的占用
private struct ShelfCapacityView: View {
    @ObservedObject var store: NotchShelfStore

    var body: some View {
        HStack {
            Text("当前占用")
            Spacer()
            Text("\(store.items.count) 项 · \(Self.formatBytes(store.ownedFilesBytes()))")
                .foregroundStyle(.secondary)
        }
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.0f KB", kb) }
        let mb = kb / 1024
        if mb < 1024 { return String(format: "%.1f MB", mb) }
        return String(format: "%.2f GB", mb / 1024)
    }
}

/// 把设置窗口的 NSAppearance 设成与主题相反的一套（保证 AppKit 控件、AColor 都一起反色），
/// 并监听系统外观切换、窗口重新出现时回调刷新。
private struct SettingsInvertedAppearanceSync: NSViewRepresentable {
    let settingsUsesDark: Bool
    let onSystemAppearanceChanged: () -> Void

    func makeNSView(context: Context) -> SyncView {
        let view = SyncView()
        view.onSystemAppearanceChanged = onSystemAppearanceChanged
        return view
    }

    func updateNSView(_ nsView: SyncView, context: Context) {
        nsView.onSystemAppearanceChanged = onSystemAppearanceChanged
        nsView.applyInvertedAppearance(settingsUsesDark: settingsUsesDark)
    }

    final class SyncView: NSView {
        var onSystemAppearanceChanged: (() -> Void)?
        private var distributedToken: NSObjectProtocol?
        private var activeToken: NSObjectProtocol?
        private var appliedDark: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                removeObservers()
                return
            }
            installObserversIfNeeded()
            applyInvertedAppearance(settingsUsesDark: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua)
        }

        private func installObserversIfNeeded() {
            guard distributedToken == nil else { return }
            distributedToken = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.onSystemAppearanceChanged?()
                }
            }
            activeToken = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.onSystemAppearanceChanged?()
                }
            }
        }

        private func removeObservers() {
            if let token = distributedToken {
                DistributedNotificationCenter.default().removeObserver(token)
                distributedToken = nil
            }
            if let token = activeToken {
                NotificationCenter.default.removeObserver(token)
                activeToken = nil
            }
        }

        func applyInvertedAppearance(settingsUsesDark: Bool) {
            guard let window else { return }
            if appliedDark == settingsUsesDark, window.appearance?.name == (settingsUsesDark ? .darkAqua : .aqua) {
                return
            }
            appliedDark = settingsUsesDark
            window.appearance = NSAppearance(named: settingsUsesDark ? .darkAqua : .aqua)
            window.invalidateShadow()
        }

        deinit {
            if let token = distributedToken {
                DistributedNotificationCenter.default().removeObserver(token)
            }
            if let token = activeToken {
                NotificationCenter.default.removeObserver(token)
            }
        }
    }
}
