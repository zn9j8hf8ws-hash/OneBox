import AppKit
import ApplicationServices
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @ObservedObject var viewModel: HistoryViewModel
    let onSettings: () -> Void

    @AppStorage("glassPreset") private var glassPresetID = GlassPresetLibrary.defaultID
    @AppStorage("showScrollTopButton") private var showScrollTopButton = true
    @AppStorage("windowPinned") private var isPanelPinned = false
    @AppStorage("accentColor") private var accentColor = AccentTheme.blue.rawValue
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

    private var glassPreset: GlassPreset { GlassPresetLibrary.preset(id: glassPresetID) }
    private var glassRadius: CGFloat { CGFloat(glassPreset.cornerRadius) }

    var body: some View {
        ZStack {
            GlassBackdrop(cornerRadius: glassRadius, preset: glassPreset)

            VStack(spacing: 0) {
                header
                if !autoPasteTrusted {
                    autoPasteBanner
                }
                if !finderExtensionEnabled && !finderBannerDismissed {
                    finderBanner
                }
                searchBar
                kindBar
                Divider().opacity(0.18)
                content
                Divider().opacity(0.18)
                footer
            }
        }
        .frame(minWidth: 320, minHeight: 420)
        .disableFocusEffects()
        .clipShape(RoundedRectangle(cornerRadius: glassRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: glassRadius, style: .continuous)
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
        .onAppear {
            if viewModel.mode != .clipboard { viewModel.mode = .clipboard }
        }
        .onDisappear { scrollTracker.stop() }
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
        .alert("清空全部记录？", isPresented: $showClearConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                viewModel.clearAll()
            }
        } message: {
            Text("这会删除 OneBox 中保存的全部剪贴板历史，无法撤销。")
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
        .padding(.horizontal, 26)
        .frame(height: 54)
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

    private func editable(_ item: ClipItem) -> Bool {
        item.kind == .text || item.kind == .url || item.kind == .richText
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(searchFocused ? accent : AppTheme.textMuted)
            TextField(
                "搜索内容或来源应用",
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
            Text("\(viewModel.totalCount) 条记录")
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.textMuted)
            Spacer()
            Button(marqueeMode ? "退出框选" : "框选") {
                marqueeMode.toggle()
                clearMarquee()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(marqueeMode ? accent : AppTheme.textMuted)
            Button("清空") {
                showClearConfirmation = true
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(AppTheme.textMuted)
            .disabled(viewModel.totalCount == 0)
        }
        .padding(.horizontal, 26)
        .frame(height: 36)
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
