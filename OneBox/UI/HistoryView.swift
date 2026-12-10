import AppKit
import ApplicationServices
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @ObservedObject var viewModel: HistoryViewModel
    let onSettings: () -> Void

    @AppStorage("glassOpacity") private var glassOpacity = 0.55
    @AppStorage("glassHighlightOpacity") private var glassHighlightOpacity = 0.42
    @AppStorage("glassLiquidIntensity") private var glassLiquidIntensity = 0.65
    @AppStorage("showScrollTopButton") private var showScrollTopButton = true
    @AppStorage("windowPinned") private var isPanelPinned = false
    @AppStorage("accentColor") private var accentColor = AccentTheme.blue.rawValue
    @AppStorage("downloadMonitorEnabled") private var downloadMonitorEnabled = true
    @AppStorage("downloadFolderPath") private var downloadFolderPath = AppPaths.defaultDownloadFolderPath
    @AppStorage("showCopyGroup") private var showCopyGroup = true
    @AppStorage("showDownloadGroup") private var showDownloadGroup = true
    @AppStorage("marqueeSelectionEnabled") private var marqueeSelectionEnabled = true
    @ObservedObject private var modifierMonitor = ModifierKeyMonitor.shared
    @StateObject private var scrollTracker = ScrollActivityTracker()
    @FocusState private var searchFocused: Bool
    @State private var showClearConfirmation = false
    @State private var editingItem: ClipItem?
    @State private var showScrollTop = false
    @State private var rowFrames: [String: CGRect] = [:]
    @State private var marqueeStart: CGPoint?
    @State private var marqueeCurrent: CGPoint?
    @State private var autoPasteTrusted = AXIsProcessTrusted()
    @State private var finderExtensionEnabled = FinderExtensionStatus.current() == .enabled
    @State private var finderBannerDismissed = UserDefaults.standard.bool(forKey: "finderBannerDismissed")
    @State private var marqueeMode = false
    @State private var isDropTarget = false

    var body: some View {
        ZStack {
            GlassBackdrop()
            AppTheme.glassVeil(glassOpacity)
                .ignoresSafeArea()
            LinearGradient(
                colors: [
                    AppTheme.glassSheen(glassLiquidIntensity),
                    AppTheme.glassTint(glassLiquidIntensity, accent: accent),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                if !autoPasteTrusted {
                    autoPasteBanner
                }
                if !finderExtensionEnabled && !finderBannerDismissed {
                    finderBanner
                }
                modeBar
                searchBar
                if viewModel.mode == .clipboard {
                    kindBar
                }
                Divider().opacity(0.18)
                if viewModel.mode == .clipboard {
                    content
                } else {
                    downloadsContent
                }
                Divider().opacity(0.18)
                footer
            }
        }
        .frame(minWidth: 320, minHeight: 420)
        .disableFocusEffects()
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            AppTheme.innerTop.opacity(min(glassHighlightOpacity + 0.10, 1)),
                            AppTheme.hairline
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.6
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(accent, lineWidth: isDropTarget ? 2 : 0)
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTarget) { providers in
            for provider in providers {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    var url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let itemURL = item as? URL {
                        url = itemURL
                    } else if let nsURL = item as? NSURL {
                        url = nsURL as URL
                    }
                    if let url {
                        DispatchQueue.main.async {
                            NotificationCenter.default.post(name: .oneBoxImportDroppedFiles, object: [url])
                        }
                    }
                }
            }
            return true
        }
        .onAppear { ensureVisibleMode() }
        .onDisappear { scrollTracker.stop() }
        .onChange(of: showCopyGroup) { _ in ensureVisibleMode() }
        .onChange(of: showDownloadGroup) { _ in ensureVisibleMode() }
        .onChange(of: viewModel.mode) { _ in
            searchFocused = false
            rowFrames = [:]
            clearMarquee()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            autoPasteTrusted = AXIsProcessTrusted()
            finderExtensionEnabled = FinderExtensionStatus.current() == .enabled
        }
        .onReceive(NotificationCenter.default.publisher(for: .oneBoxFocusSearch)) { _ in
            searchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .oneBoxEscapeRequested)) { notification in
            guard let result = notification.object as? EscapeHandlingResult else { return }
            if !viewModel.searchText.isEmpty {
                viewModel.searchText = ""
                result.handled = true
                return
            }
            if searchFocused {
                searchFocused = false
                result.handled = true
                return
            }
            if marqueeMode {
                marqueeMode = false
                clearMarquee()
                result.handled = true
                return
            }
            if viewModel.clearSelectionIfNeeded() {
                result.handled = true
            }
        }
        .onHover { hovering in
            NotificationCenter.default.post(name: .oneBoxHoverChanged, object: hovering)
        }
        .alert(viewModel.mode == .clipboard ? "清空全部记录？" : "清空下载记录？", isPresented: $showClearConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                if viewModel.mode == .clipboard {
                    viewModel.clearAll()
                } else {
                    viewModel.clearDownloads()
                }
            }
        } message: {
            Text(viewModel.mode == .clipboard
                 ? "这会删除 OneBox 中保存的全部剪贴板历史，无法撤销。"
                 : "这会移除下载列表记录，但不会删除磁盘上的文件。")
        }
        .sheet(item: $editingItem) { item in
            EditClipSheet(item: item) { text in
                viewModel.updateText(item, text: text)
                editingItem = nil
            } onCancel: {
                editingItem = nil
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "shippingbox.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
            Text("OneBox")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.textStrong)
            Spacer()
            headerButton(
                icon: isPanelPinned ? "pin.fill" : "pin",
                active: isPanelPinned,
                help: isPanelPinned ? "取消窗口置顶" : "窗口置顶"
            ) {
                isPanelPinned.toggle()
                NotificationCenter.default.post(name: .oneBoxWindowPinnedChanged, object: isPanelPinned)
            }
            headerButton(icon: "text.bubble", help: "常用语") {
                NotificationCenter.default.post(name: .oneBoxOpenSnippets, object: nil)
            }
            headerButton(icon: "gearshape", help: "设置", action: onSettings)
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(WindowDragHandle())
    }

    private func headerButton(
        icon: String,
        active: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? accent : AppTheme.textBody)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(active ? accent.opacity(0.13) : AppTheme.chipFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(
                            active ? accent.opacity(0.38) : AppTheme.hairline,
                            lineWidth: 0.5
                        )
                )
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(help)
    }

    private var accent: Color {
        AccentTheme.color(for: accentColor)
    }

    private var autoPasteBanner: some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.shield")
                .foregroundStyle(Color.orange)
            Text("自动粘贴到微信需要辅助功能权限")
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.textBody)
            Spacer()
            Button("去开启") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(accent)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.08))
    }


    private var finderBanner: some View {
        HStack(spacing: 7) {
            Image(systemName: "cursorarrow.click.2")
                .foregroundStyle(Color.orange)
            Text("Finder 右键菜单未启用")
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.textBody)
            Spacer()
            Button("去开启") {
                FinderExtensionStatus.openExtensionSettings()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(accent)
            Button {
                finderBannerDismissed = true
                UserDefaults.standard.set(true, forKey: "finderBannerDismissed")
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(AppTheme.textMuted)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.08))
    }

    private var modeBar: some View {
        HStack(spacing: 6) {
            ForEach(visibleModes) { mode in
                modeButton(mode)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func modeButton(_ mode: LibraryMode) -> some View {
        let active = viewModel.mode == mode
        return Button {
            viewModel.mode = mode
        } label: {
            Text(mode.title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(active ? AppTheme.onAccent : AppTheme.textBody)
                .frame(maxWidth: .infinity)
                .frame(height: 27)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: active
                                    ? [accent.opacity(0.96), accent.opacity(0.74)]
                                    : [AppTheme.chipFill, AppTheme.chipFill.opacity(0.75)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(
                            active ? accent.opacity(0.52) : AppTheme.hairline,
                            lineWidth: 0.5
                        )
                )
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    private var visibleModes: [LibraryMode] {
        var modes: [LibraryMode] = []
        if showCopyGroup { modes.append(.clipboard) }
        if showDownloadGroup { modes.append(.downloads) }
        return modes.isEmpty ? LibraryMode.allCases : modes
    }

    private func ensureVisibleMode() {
        if !visibleModes.contains(viewModel.mode) {
            viewModel.mode = visibleModes.first ?? .clipboard
        }
    }

    private func editable(_ item: ClipItem) -> Bool {
        item.kind == .text || item.kind == .url || item.kind == .richText
    }

    private func isDownloadMultiSelected(_ item: DownloadItem) -> Bool {
        viewModel.selectedDownloadIDs.count > 1 && viewModel.selectedDownloadIDs.contains(item.id)
    }

    private func downloadDragURLs(for item: DownloadItem) -> [URL] {
        let items = isDownloadMultiSelected(item) ? viewModel.selectedDownloads : [item]
        return items
            .filter { !viewModel.missingDownloadIDs.contains($0.id) }
            .map { URL(fileURLWithPath: $0.filePath) }
    }

    private func downloadDragMenuEntries(for item: DownloadItem) -> [DragMenuEntry] {
        let count = viewModel.selectedDownloadIDs.count
        return [
            DragMenuEntry(title: "快速查看") {
                if isDownloadMultiSelected(item) {
                    viewModel.previewSelectedDownloads()
                } else {
                    viewModel.selectDownload(item.id, extending: false)
                    viewModel.previewSelectedDownloads()
                }
            },
            DragMenuEntry(title: "打开") {
                viewModel.openDownload(item)
            },
            DragMenuEntry(title: "在访达中显示") {
                viewModel.revealDownload(item)
            },
            DragMenuEntry(title: "复制路径") {
                viewModel.copyDownloadPath(item)
            },
            DragMenuEntry(title: item.isPinned ? "取消置顶" : "置顶") {
                viewModel.toggleDownloadPin(item)
            },
            .separator,
            DragMenuEntry(
                title: isDownloadMultiSelected(item)
                    ? "从列表移除 \(count) 项"
                    : "从列表移除",
                isDestructive: true
            ) {
                removeDownloadFromMenu(item)
            },
            DragMenuEntry(
                title: isDownloadMultiSelected(item)
                    ? "移除并删除 \(count) 个源文件"
                    : "从列表移除并删除源文件",
                isDestructive: true
            ) {
                deleteDownloadFilesFromMenu(item)
            }
        ]
    }

    private func removeDownloadFromMenu(_ item: DownloadItem) {
        if isDownloadMultiSelected(item) {
            viewModel.removeDownloads(viewModel.selectedDownloads)
        } else {
            viewModel.removeDownload(item)
        }
    }

    private func deleteDownloadFilesFromMenu(_ item: DownloadItem) {
        if isDownloadMultiSelected(item) {
            NotificationCenter.default.post(name: .oneBoxDeleteSelectedDownloadFiles, object: nil)
        } else {
            NotificationCenter.default.post(name: .oneBoxDeleteDownloadFile, object: item)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(searchFocused ? accent : AppTheme.textMuted)
            TextField(
                viewModel.mode == .clipboard ? "搜索内容或来源应用" : "搜索下载文件",
                text: $viewModel.searchText
            )
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($searchFocused)
                .onSubmit { viewModel.activateSelected() }
            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.textMuted)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(AppTheme.chipFillStrong))
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(searchFocused ? AppTheme.chipFillStrong : AppTheme.chipFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    searchFocused ? accent.opacity(0.48) : AppTheme.hairline,
                    lineWidth: searchFocused ? 0.9 : 0.5
                )
        )
        .animation(.easeOut(duration: 0.16), value: searchFocused)
        .padding(.horizontal, 14)
        .padding(.bottom, 9)
    }

    private var kindBar: some View {
        HStack(spacing: 6) {
            ForEach(ClipFilter.allCases) { filter in
                kindButton(filter)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 9)
        .animation(.easeOut(duration: 0.14), value: viewModel.kindFilter)
    }

    private func kindButton(_ filter: ClipFilter) -> some View {
        let active = viewModel.kindFilter == filter
        return Button {
            viewModel.kindFilter = filter
        } label: {
            Text(filter.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? AppTheme.onAccent : AppTheme.textBody)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? accent.opacity(0.92) : AppTheme.chipFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(active ? accent.opacity(0.52) : AppTheme.hairline, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    private var content: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        Color.clear
                            .frame(height: 1)
                            .id("onebox-scroll-top")
                            .background(
                                GeometryReader { geometry in
                                    Color.clear.preference(
                                        key: ScrollOffsetPreferenceKey.self,
                                        value: -geometry.frame(in: .named("onebox-scroll")).minY
                                    )
                                }
                            )
                        if let errorMessage = viewModel.errorMessage {
                            errorState(errorMessage)
                        } else if viewModel.items.isEmpty {
                            emptyState
                        } else {
                            ForEach(viewModel.items) { item in
                                ClipRowView(
                                    item: item,
                                    isSelected: viewModel.selectedClipIDs.contains(item.id),
                                    imageStore: viewModel.imageStore,
                                    query: viewModel.searchText,
                                    commandKeyDown: modifierMonitor.commandPressed,
                                    isScrolling: scrollTracker.isScrolling,
                                    onToggleSelection: {
                                        viewModel.selectClip(item.id, extending: true)
                                    },
                                    onActivate: {
                                        searchFocused = false
                                        let extending = NSEvent.modifierFlags.contains(.command)
                                        viewModel.selectClip(item.id, extending: extending)
                                        if !extending {
                                            viewModel.activate(item)
                                        }
                                    },
                                    onTogglePin: {
                                        viewModel.togglePin(item)
                                    },
                                    onEdit: editable(item) ? {
                                        editingItem = item
                                    } : nil,
                                    onDelete: {
                                        viewModel.delete(item)
                                    }
                                )
                                .id(item.id)
                                .background {
                                    if !scrollTracker.isScrolling || marqueeMode {
                                        GeometryReader { geometry in
                                            Color.clear.preference(
                                                key: RowFramePreferenceKey.self,
                                                value: ["clip-\(item.id)": geometry.frame(in: .named("onebox-scroll"))]
                                            )
                                        }
                                    }
                                }
                                .onDrag { dragProvider(for: item) }
                                .contextMenu {
                                    Button("粘贴") {
                                        viewModel.activate(item)
                                    }
                                    if editable(item) {
                                        Button("粘贴为纯文本") {
                                            viewModel.activate(item, plainText: true)
                                        }
                                    }
                                    Button("复制") {
                                        viewModel.copy(item)
                                    }
                                    if editable(item) {
                                        Button("编辑") { editingItem = item }
                                    }
                                    Button(item.isPinned ? "取消置顶" : "置顶") {
                                        viewModel.togglePin(item)
                                    }
                                    Button("分享…") { viewModel.share(item) }
                                    Divider()
                                    Button("删除", role: .destructive) { viewModel.delete(item) }
                                }
                            }
                            Color.clear.frame(height: 4).id("onebox-list-bottom")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(ScrollViewConfigurator().allowsHitTesting(false))
                    .allowsHitTesting(!marqueeMode)
                    .background(marqueeBackground(for: .clipboard))
                    .overlay {
                        if marqueeMode {
                            marqueeCaptureArea(for: .clipboard, coordinateSpace: "onebox-scroll")
                        }
                    }
                    .overlay(alignment: .topLeading) { marqueeOverlay }
                    .onPreferenceChange(RowFramePreferenceKey.self) { rowFrames = $0 }
                }
                .coordinateSpace(name: "onebox-scroll")
                .simultaneousGesture(blankClickGesture(coordinateSpace: "onebox-scroll"))
                .onPreferenceChange(ScrollOffsetPreferenceKey.self) { offset in
                    updateScrollActivity(offset: offset, showTopButton: true)
                }

                if showScrollTopButton && showScrollTop && !viewModel.items.isEmpty {
                    Button {
                        proxy.scrollTo("onebox-scroll-top", anchor: .top)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.textBody)
                            .frame(width: 28, height: 28)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(AppTheme.cardEdge, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .padding(12)
                }
            }
            .onChange(of: viewModel.openGeneration) { _ in
                if let first = viewModel.items.first {
                    proxy.scrollTo(first.id, anchor: .top)
                }
            }
            .onChange(of: viewModel.selectedID) { selectedID in
                guard let selectedID else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(selectedID, anchor: .center)
                }
            }
        }
    }

    private var emptyStateText: String {
        if !viewModel.searchText.isEmpty {
            return "没有找到匹配内容"
        }
        if viewModel.kindFilter != .all {
            return "该类型下暂无记录"
        }
        return "复制任何内容后，这里会出现记录"
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: "clipboard")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(AppTheme.textGhost)
            Text(emptyStateText)
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private var downloadsContent: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear
                            .frame(height: 1)
                            .id("onebox-downloads-top")
                            .background(
                                GeometryReader { geometry in
                                    Color.clear.preference(
                                        key: ScrollOffsetPreferenceKey.self,
                                        value: -geometry.frame(in: .named("onebox-download-scroll")).minY
                                    )
                                }
                            )
                        if viewModel.downloads.isEmpty {
                            downloadsEmptyState
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(viewModel.downloadGroups) { group in
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 8) {
                                            Text(group.title)
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(AppTheme.textMuted)
                                            Rectangle()
                                                .fill(AppTheme.hairline)
                                                .frame(height: 0.5)
                                        }
                                        .padding(.horizontal, 14)
                                        LazyVGrid(
                                            columns: [GridItem(.adaptive(minimum: 98), spacing: 8)],
                                            spacing: 8
                                        ) {
                                            ForEach(group.items) { item in
                                                DownloadGridItemView(
                                                    item: item,
                                                    isSelected: viewModel.selectedDownloadIDs.contains(item.id),
                                                    isMissing: viewModel.missingDownloadIDs.contains(item.id),
                                                    query: viewModel.searchText,
                                                    isScrolling: scrollTracker.isScrolling,
                                                    dragFileURLs: downloadDragURLs(for: item),
                                                    dragMenuEntries: downloadDragMenuEntries(for: item),
                                                    onActivate: {
                                                        searchFocused = false
                                                        viewModel.selectDownload(
                                                            item.id,
                                                            extending: NSEvent.modifierFlags.contains(.command)
                                                        )
                                                    },
                                                    onToggleSelection: {
                                                        viewModel.toggleDownloadSelection(item.id)
                                                    }
                                                )
                                                .id(item.id)
                                                .background {
                                                    if !scrollTracker.isScrolling || marqueeMode {
                                                        GeometryReader { geometry in
                                                            Color.clear.preference(
                                                                key: RowFramePreferenceKey.self,
                                                                value: ["download-\(item.id)": geometry.frame(in: .named("onebox-download-scroll"))]
                                                            )
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        .allowsHitTesting(!marqueeMode)
                                        .padding(.horizontal, 14)
                                    }
                                }
                            }
                            .padding(.vertical, 6)
                            .background(ScrollViewConfigurator().allowsHitTesting(false))
                        }
                    }
                    .background(marqueeBackground(for: .downloads))
                    .overlay {
                        if marqueeMode {
                            marqueeCaptureArea(for: .downloads, coordinateSpace: "onebox-download-scroll")
                        }
                    }
                    .overlay(alignment: .topLeading) { marqueeOverlay }
                    .onPreferenceChange(RowFramePreferenceKey.self) { rowFrames = $0 }
                }
                .coordinateSpace(name: "onebox-download-scroll")
                .simultaneousGesture(blankClickGesture(coordinateSpace: "onebox-download-scroll"))
                .onPreferenceChange(ScrollOffsetPreferenceKey.self) { offset in
                    updateScrollActivity(offset: offset, showTopButton: false)
                }
            }
            .onChange(of: viewModel.openGeneration) { _ in
                proxy.scrollTo("onebox-downloads-top", anchor: .top)
            }
            .onChange(of: viewModel.mode) { _ in
                proxy.scrollTo("onebox-downloads-top", anchor: .top)
            }
            .onChange(of: viewModel.selectedDownloadID) { selectedID in
                guard let selectedID else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(selectedID, anchor: .center)
                }
            }
        }
    }

    private func dragProvider(for item: ClipItem) -> NSItemProvider {
        switch item.kind {
        case .image:
            if let path = item.imagePath, let provider = NSItemProvider(contentsOf: URL(fileURLWithPath: path)) {
                return provider
            }
        case .file:
            if let path = item.filePaths.first, let provider = NSItemProvider(contentsOf: URL(fileURLWithPath: path)) {
                return provider
            }
        case .text, .richText, .url:
            break
        }
        return NSItemProvider(object: item.text as NSString)
    }

    private var marqueeRect: CGRect? {
        guard let marqueeStart, let marqueeCurrent else { return nil }
        return CGRect(
            x: min(marqueeStart.x, marqueeCurrent.x),
            y: min(marqueeStart.y, marqueeCurrent.y),
            width: abs(marqueeCurrent.x - marqueeStart.x),
            height: abs(marqueeCurrent.y - marqueeStart.y)
        )
    }

    private var marqueeOverlay: some View {
        Group {
            if let rect = marqueeRect, rect.width > 2 || rect.height > 2 {
                Rectangle()
                    .fill(accent.opacity(0.12))
                    .overlay(Rectangle().stroke(accent.opacity(0.55), lineWidth: 1))
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .allowsHitTesting(false)
            }
        }
    }

    private func marqueeBackground(for mode: LibraryMode) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .allowsHitTesting(marqueeSelectionEnabled)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named(mode == .clipboard ? "onebox-scroll" : "onebox-download-scroll"))
                    .onChanged { value in
                        guard marqueeSelectionEnabled else { return }
                        if marqueeStart == nil { marqueeStart = value.startLocation }
                        marqueeCurrent = value.location
                    }
                    .onEnded { _ in
                        applyMarqueeSelection(for: mode)
                    }
            )
    }

    private func marqueeCaptureArea(for mode: LibraryMode, coordinateSpace: String) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named(coordinateSpace))
                    .onChanged { value in
                        if marqueeStart == nil { marqueeStart = value.startLocation }
                        marqueeCurrent = value.location
                    }
                    .onEnded { _ in
                        applyMarqueeSelection(for: mode)
                    }
            )
    }

    private func applyMarqueeSelection(for mode: LibraryMode) {
        defer { clearMarquee() }
        guard let rect = marqueeRect, rect.width > 3 || rect.height > 3 else { return }
        let selectedKeys = rowFrames
            .filter { rect.intersects($0.value) }
            .map(\.key)
        if mode == .clipboard {
            let ids = Set(selectedKeys.compactMap { key -> Int64? in
                guard key.hasPrefix("clip-") else { return nil }
                return Int64(key.dropFirst(5))
            })
            viewModel.selectClips(ids: ids)
        } else {
            let ids = Set(selectedKeys.compactMap { key -> Int64? in
                guard key.hasPrefix("download-") else { return nil }
                return Int64(key.dropFirst(9))
            })
            viewModel.selectDownloads(ids: ids)
        }
    }

    private func clearMarquee() {
        marqueeStart = nil
        marqueeCurrent = nil
    }

    private func updateScrollActivity(offset: CGFloat, showTopButton: Bool) {
        if showTopButton {
            let shouldShow = offset > 160
            if showScrollTop != shouldShow {
                showScrollTop = shouldShow
            }
        }

        scrollTracker.touch()
    }

    private func clearSelectionAndFocus() {
        searchFocused = false
        viewModel.clearSelection()
    }

    private func blankClickGesture(coordinateSpace: String) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
            .onEnded { value in
                guard abs(value.translation.width) < 4,
                      abs(value.translation.height) < 4 else { return }
                let clickedRow = rowFrames.values.contains { $0.contains(value.startLocation) }
                if !clickedRow {
                    clearSelectionAndFocus()
                }
            }
    }

    private var downloadsEmptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: downloadMonitorEnabled ? "arrow.down.doc" : "pause.circle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(AppTheme.textGhost)
            Text(downloadMonitorEnabled ? "监控目录中还没有下载文件" : "下载监控已关闭")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.textMuted)
            Text(downloadFolderPath)
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.textMuted)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 28)
            Button("导入目录中的现有文件") {
                NotificationCenter.default.post(name: .oneBoxImportExistingDownloads, object: nil)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 24))
                .foregroundStyle(Color.orange)
            Text(message)
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
                .foregroundStyle(AppTheme.textBody)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(viewModel.mode == .clipboard
                 ? "\(viewModel.totalCount) 条记录"
                 : "\(viewModel.downloadTotalCount) 个文件\(viewModel.missingDownloadIDs.isEmpty ? "" : "（\(viewModel.missingDownloadIDs.count) 个失效）")")
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.textMuted)
            Spacer()
            if viewModel.mode == .downloads && !viewModel.selectedDownloads.isEmpty {
                Button("快速查看") { viewModel.previewSelectedDownloads() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(AppTheme.textBody)
            }
            if viewModel.mode == .downloads && viewModel.selectedDownloadIDs.count > 1 {
                Text("已选 \(viewModel.selectedDownloadIDs.count) 项")
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.textMuted)
            }
            Button(marqueeMode ? "退出框选" : "框选") {
                marqueeMode.toggle()
                clearMarquee()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(marqueeMode ? accent : AppTheme.textMuted)
            if viewModel.mode == .downloads && viewModel.hasMissingDownloads {
                Button("清理失效") { viewModel.clearMissingDownloads() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.red.opacity(0.6))
            }
            Button("清空") {
                showClearConfirmation = true
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(AppTheme.textMuted)
            .disabled(viewModel.mode == .clipboard ? viewModel.totalCount == 0 : viewModel.downloadTotalCount == 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 26)
        .background(AppTheme.fillFaint)
    }
}

private struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct RowFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct EditClipSheet: View {
    let item: ClipItem
    let onSave: (String) -> Void
    let onCancel: () -> Void
    @State private var text: String

    init(item: ClipItem, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.item = item
        self.onSave = onSave
        self.onCancel = onCancel
        _text = State(initialValue: item.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("编辑记录")
                .font(.system(size: 15, weight: .semibold))
            TextEditor(text: $text)
                .font(.system(size: 12))
                .frame(minHeight: 220)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存") { onSave(text) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 460)
    }
}
