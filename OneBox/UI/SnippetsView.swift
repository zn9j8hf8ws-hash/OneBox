import AppKit
import SwiftUI

// MARK: - 设计令牌

/// 常用语沿用全局令牌，深浅色由 AppTheme 解析，这里只做名字映射。
private enum SnippetTheme {
    static let canvas = AppTheme.canvasFill
    static let border = AppTheme.hairline
    static let ink = AppTheme.textStrong
    static let inkStrong = AppTheme.textStrong
    static let muted = AppTheme.textMuted
    static let sub = AppTheme.textBody
    static let blue = AppTheme.brand
    static let blueDark = AppTheme.brandDeep
    static let blueSoft = AppTheme.brandSoft
    static let pillBg = AppTheme.pillBg
    static let pillInk = AppTheme.pillInk
    static let hover = AppTheme.hoverFill
    static let redInk = AppTheme.redInk
    static let redSoft = AppTheme.redSoft
}

// MARK: - 主视图

struct SnippetsView: View {
    @ObservedObject var viewModel: HistoryViewModel
    let onClose: () -> Void
    @AppStorage("accentColor") private var accentColor = AccentTheme.blue.rawValue
    @AppStorage("glassPreset") private var glassPresetID = GlassPresetLibrary.defaultID
    @State private var adaptiveActive = AdaptiveGlassSetting.isActive
    @State private var toneDark = false

    private var systemIsDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private var effectiveDark: Bool {
        adaptiveActive ? toneDark : systemIsDark
    }

    private var snippetsPreset: GlassPreset { GlassPresetLibrary.preset(id: glassPresetID) }
    private var snippetsRadius: CGFloat { CGFloat(snippetsPreset.cornerRadius) }

    @State private var query = ""
    @State private var editingSnippet: Snippet?
    @State private var collapsedGroups: Set<String> = []
    @State private var groupOrder: [String] = []
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Rectangle()
                .fill(SnippetTheme.border)
                .frame(height: 1)
            list
        }
        .padding(.top, 10)
        .background {
            if adaptiveActive {
                AdaptiveGlassSurface(mode: .realBackdrop, cornerRadius: snippetsRadius) { dark in
                    if toneDark != dark { toneDark = dark }
                }
                .ignoresSafeArea()
            } else {
                GlassBackdrop(cornerRadius: snippetsRadius, preset: snippetsPreset)
                    .ignoresSafeArea()
            }
        }
        .environment(\.colorScheme, effectiveDark ? .dark : .light)
        .frame(minWidth: 460, minHeight: 360)
        .clipShape(RoundedRectangle(cornerRadius: snippetsRadius, style: .continuous))
        .onReceive(NotificationCenter.default.publisher(for: .oneBoxSettingsChanged)) { _ in
            adaptiveActive = AdaptiveGlassSetting.isActive
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            adaptiveActive = AdaptiveGlassSetting.isActive
        }
        .disableFocusEffects()
                .onAppear {
            adaptiveActive = AdaptiveGlassSetting.isActive
            viewModel.loadSnippets()
            groupOrder = UserDefaults.standard.stringArray(forKey: "snippetGroupOrder") ?? []
            focusSearchSoon()
        }
        .onReceive(NotificationCenter.default.publisher(for: .oneBoxFocusSnippetsSearch)) { _ in
            focusSearchSoon()
        }
        .sheet(item: $editingSnippet) { snippet in
            SnippetEditorSheet(
                snippet: snippet,
                groupSuggestions: existingGroupNames
            ) { newTitle, newContent, newGroup in
                if snippet.id == 0 {
                    viewModel.addSnippet(title: newTitle, content: newContent, group: newGroup)
                } else {
                    viewModel.updateSnippet(snippet, title: newTitle, content: newContent, group: newGroup)
                }
                editingSnippet = nil
            } onCancel: {
                editingSnippet = nil
            }
        }
    }

    // MARK: 顶部工具栏

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(SnippetTheme.muted)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(AppTheme.chipFill))
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("关闭")

            searchField
            newButton
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(WindowDragHandle())
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SnippetTheme.muted)

            TextField("搜索常用语，回车粘贴第一条", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($searchFocused)
                .onSubmit { pasteFirstMatch() }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(SnippetTheme.muted)
                }
                .buttonStyle(.plain)
                .focusable(false)
            }

            Text("↩")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(SnippetTheme.muted)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(AppTheme.chipFill)
                )
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppTheme.fieldFill)
                .shadow(color: AppTheme.shadowTight, radius: 3, x: 0, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(SnippetTheme.border, lineWidth: 1)
        )
    }

    private var newButton: some View {
        Button {
            editingSnippet = Snippet(id: 0, title: "", content: "", createdAt: Date(), groupName: "")
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .bold))
                Text("新建")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(AppTheme.onAccent)
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [SnippetTheme.blue, SnippetTheme.blueDark],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: SnippetTheme.blue.opacity(0.22), radius: 4, x: 0, y: 1)
            )
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    // MARK: 列表

    private var list: some View {
        GeometryReader { geo in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(snippetGroups) { group in
                        Section {
                            if !collapsedGroups.contains(group.key) {
                                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, snippet in
                                    VStack(spacing: 0) {
                                        SnippetListRow(
                                            snippet: snippet,
                                            accent: accent,
                                            isStriped: index % 2 == 1,
                                            onCopy: { viewModel.copySnippet(snippet) },
                                            onPaste: { paste(snippet) },
                                            onEdit: { editingSnippet = snippet },
                                            onDelete: { viewModel.deleteSnippet(snippet) }
                                        )
                                        .dropDestination(for: String.self) { items, _ in
                                            guard let payload = items.first else { return false }
                                            return handleDrop(payload, onto: snippet)
                                        }
                                        if index < group.items.count - 1 {
                                            Rectangle()
                                                .fill(SnippetTheme.border)
                                                .frame(height: 0.5)
                                                .padding(.horizontal, 16)
                                        }
                                    }
                                }

                                // 组末尾落点：拖到这里 = 移到本组最后
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 14)
                                    .contentShape(Rectangle())
                                    .dropDestination(for: String.self) { items, _ in
                                        guard let payload = items.first else { return false }
                                        return handleDrop(payload, appendTo: group)
                                    }
                            }
                        } header: {
                            groupHeader(group)
                        }
                    }

                    // 底部空白落点：拖到列表末尾 = 移到最后一组最后
                    if let lastGroup = snippetGroups.last {
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .dropDestination(for: String.self) { items, _ in
                                guard let payload = items.first else { return false }
                                return handleDrop(payload, appendTo: lastGroup)
                            }
                    }
                }
                .frame(minHeight: geo.size.height, alignment: .top)
                .padding(.bottom, 12)
            }
            .background(ScrollViewConfigurator().allowsHitTesting(false))
        }
        .overlay {
            if snippetGroups.isEmpty {
                emptyState
            }
        }
    }

    private func groupHeader(_ group: SnippetGroup) -> some View {
        let collapsed = collapsedGroups.contains(group.key)
        return Button {
            if collapsed {
                collapsedGroups.remove(group.key)
            } else {
                collapsedGroups.insert(group.key)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(SnippetTheme.muted)

                Text(group.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SnippetTheme.ink)
                    .draggable("g:\(group.key)") {
                        Text(group.name)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AppTheme.fieldFill)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }

                Text("\(group.items.count)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(SnippetTheme.pillInk)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule().fill(SnippetTheme.pillBg)
                    )

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .background(AppTheme.groupHeaderFill)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .dropDestination(for: String.self) { items, _ in
            guard let payload = items.first else { return false }
            return handleDrop(payload, ontoGroup: group)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: query.isEmpty ? "text.badge.plus" : "magnifyingglass")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(SnippetTheme.muted.opacity(0.7))
            Text(query.isEmpty ? "还没有常用语，点右上角“新建”添加" : "没有匹配的常用语")
                .font(.system(size: 11))
                .foregroundStyle(SnippetTheme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 数据

    private struct SnippetGroup: Identifiable {
        let key: String
        let name: String
        let items: [Snippet]
        var id: String { key }
    }

    private var filteredSnippets: [Snippet] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return viewModel.snippets }
        return viewModel.snippets.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.content.localizedCaseInsensitiveContains(trimmed)
                || $0.groupName.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var snippetGroups: [SnippetGroup] {
        let bucket = Dictionary(grouping: filteredSnippets) {
            $0.groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var result: [SnippetGroup] = bucket.keys
            .filter { !$0.isEmpty }
            .sorted { left, right in
                let li = groupOrder.firstIndex(of: left) ?? Int.max
                let ri = groupOrder.firstIndex(of: right) ?? Int.max
                if li != ri { return li < ri }
                return left.localizedStandardCompare(right) == .orderedAscending
            }
            .map { SnippetGroup(key: $0, name: $0, items: bucket[$0] ?? []) }
        if let loose = bucket[""], !loose.isEmpty {
            result.append(SnippetGroup(key: "", name: "未分组", items: loose))
        }
        return result
    }

    private var existingGroupNames: [String] {
        Array(Set(viewModel.snippets.map {
            $0.groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: 动作

    private func focusSearchSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            searchFocused = true
        }
    }

    private func paste(_ snippet: Snippet) {
        onClose()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            viewModel.pasteSnippet(snippet)
        }
    }

    private func handleDrop(_ payload: String, onto target: Snippet) -> Bool {
        guard payload.hasPrefix("s:"), let id = Int64(payload.dropFirst(2)) else { return false }
        viewModel.moveSnippet(id: id, before: target.id)
        return true
    }

    private func handleDrop(_ payload: String, ontoGroup group: SnippetGroup) -> Bool {
        if payload.hasPrefix("s:") {
            guard let id = Int64(payload.dropFirst(2)), let first = group.items.first else { return false }
            viewModel.moveSnippet(id: id, before: first.id)
            return true
        }
        if payload.hasPrefix("g:") {
            let key = String(payload.dropFirst(2))
            return moveGroup(key, before: group.key)
        }
        return false
    }

    /// 拖到组末尾 / 列表底部空白：条目移到该组最后，分组移到整个列表最后
    private func handleDrop(_ payload: String, appendTo group: SnippetGroup) -> Bool {
        if payload.hasPrefix("s:") {
            guard let id = Int64(payload.dropFirst(2)), id != group.items.last?.id else { return false }
            viewModel.moveSnippetToEnd(id: id, group: group.key)
            return true
        }
        if payload.hasPrefix("g:") {
            return moveGroupToEnd(String(payload.dropFirst(2)))
        }
        return false
    }

    /// 把分组拖到整个列表最后
    private func moveGroupToEnd(_ key: String) -> Bool {
        var order = snippetGroups.map(\.key).filter { !$0.isEmpty }
        guard let from = order.firstIndex(of: key) else { return false }
        order.remove(at: from)
        order.append(key)
        groupOrder = order
        UserDefaults.standard.set(order, forKey: "snippetGroupOrder")
        return true
    }

    /// 把分组 key 拖到目标分组前面，顺序记在 UserDefaults
    private func moveGroup(_ key: String, before targetKey: String) -> Bool {
        guard key != targetKey else { return false }
        var order = snippetGroups.map(\.key).filter { !$0.isEmpty }
        guard let from = order.firstIndex(of: key) else { return false }
        order.remove(at: from)
        let insertAt = order.firstIndex(of: targetKey) ?? order.count
        order.insert(key, at: insertAt)
        groupOrder = order
        UserDefaults.standard.set(order, forKey: "snippetGroupOrder")
        return true
    }

    private func pasteFirstMatch() {
        guard let first = filteredSnippets.first else {
            NSSound.beep()
            return
        }
        paste(first)
    }

    private var accent: Color { AccentTheme.color(for: accentColor) }
}

// MARK: - 列表行

private struct SnippetListRow: View {
    let snippet: Snippet
    let accent: Color
    let isStriped: Bool
    let onCopy: () -> Void
    let onPaste: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var isExpanded = false
    @State private var isHovered = false
    @State private var justCopied = false

    var body: some View {
        Group {
            if isExpanded {
                expandedCard
            } else {
                collapsedRow
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.16)) {
                            isExpanded = true
                        }
                    }
            }
        }
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("复制", action: onCopy)
            Button("粘贴", action: onPaste)
            Divider()
            Button("编辑", action: onEdit)
            Button("删除", role: .destructive, action: onDelete)
        }
    }

    // MARK: 收起态

    private var collapsedRow: some View {
        HStack(spacing: 8) {
            Image(systemName: semanticIcon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(SnippetTheme.muted)
                .frame(width: 15)

            Text(snippet.displayTitle)
                .font(.system(size: 12.5))
                .foregroundStyle(SnippetTheme.ink)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            if isHovered {
                Button(action: onCopy) {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 9.5, weight: .medium))
                        Text("复制")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(SnippetTheme.blueDark)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(SnippetTheme.blueSoft)
                    )
                }
                .buttonStyle(.plain)
                .focusable(false)
            }

            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(SnippetTheme.muted.opacity(isHovered ? 1 : 0.55))
        }
        .padding(.horizontal, 16)
        .frame(height: 34)
        .background(rowFill)
        .draggable("s:\(snippet.id)")
    }

    // MARK: 展开态

    private var expandedCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(snippet.displayTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SnippetTheme.inkStrong)
                    .lineLimit(1)

                Spacer(minLength: 8)


                Text("\(lineCount) 个条目")
                    .font(.system(size: 10.5))
                    .foregroundStyle(SnippetTheme.muted)

                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isExpanded = false
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(SnippetTheme.muted)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.16)) {
                    isExpanded = false
                }
            }

            contentBlock
            actionBar
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AppTheme.cardSurface)
                .shadow(color: AppTheme.shadowWide, radius: 6, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(SnippetTheme.border, lineWidth: 0.8)
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(SnippetTheme.blue)
                .frame(width: 3)
                .padding(.vertical, 12)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var contentBlock: some View {
        if isCodeLike {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4),
                alignment: .leading,
                spacing: 5
            ) {
                ForEach(Array(codeLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(SnippetTheme.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(SnippetTheme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(SnippetTheme.border, lineWidth: 1)
            )
            .textSelection(.enabled)
        } else {
            Text(snippet.content)
                .font(.system(size: 12.5))
                .foregroundStyle(SnippetTheme.ink)
                .lineSpacing(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(SnippetTheme.canvas)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(SnippetTheme.border, lineWidth: 1)
                )
        }
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            pillButton(title: "复制", icon: "doc.on.doc", fg: SnippetTheme.blueDark, bg: SnippetTheme.blueSoft) {
                copyAndFlash()
            }
            pillButton(title: "编辑", icon: "pencil", fg: SnippetTheme.sub, bg: SnippetTheme.hover) {
                onEdit()
            }
            pillButton(title: "删除", icon: "trash", fg: SnippetTheme.redInk, bg: SnippetTheme.redSoft) {
                onDelete()
            }

            Spacer()

            if justCopied {
                Text("已复制")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(SnippetTheme.blue)
            }
        }
    }

    private func pillButton(
        title: String,
        icon: String,
        fg: Color,
        bg: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(bg)
            )
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    // MARK: 样式计算

    private var rowFill: Color {
        if isHovered { return SnippetTheme.hover }
        return Color.clear
    }

    private var codeLines: [String] {
        snippet.content
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var lineCount: Int {
        max(1, codeLines.count)
    }

    /// 多行、每行都不长、像验证码/号码这种，才用四列等宽网格排；正常句子仍走普通排版。
    private var isCodeLike: Bool {
        let lines = codeLines
        guard lines.count >= 4 else { return false }
        guard lines.allSatisfy({ $0.count <= 22 }) else { return false }
        let hasSentencePunctuation = lines.contains { line in
            line.contains("。") || line.contains("，") || line.contains("：") || line.contains("；")
        }
        return !hasSentencePunctuation
    }

    private var semanticIcon: String {
        let text = snippet.displayTitle + "\n" + snippet.content
        if text.contains("http://") || text.contains("https://") {
            return "link"
        }
        if text.contains("税号") || text.contains("发票") || text.contains("开户行") || text.contains("账号") {
            return "doc.text.fill"
        }
        if text.contains("公司") || text.contains("厂") || text.contains("单位名称") {
            return "building.2.fill"
        }
        if text.range(of: "1[3-9][0-9]{9}", options: .regularExpression) != nil {
            return "person.fill"
        }
        if isCodeLike {
            return "number"
        }
        return "text.alignleft"
    }

    private func copyAndFlash() {
        onCopy()
        justCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            justCopied = false
        }
    }
}

// MARK: - 窗口

final class SnippetsWindowController: NSWindowController {
    private var escMonitor: Any?
    private var resizeObserver: NSObjectProtocol?

    init(viewModel: HistoryViewModel) {
        let window = KeyableWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 460, height: 360)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.setFrameAutosaveName("OneBox.SnippetsWindow")
        if !window.setFrameUsingName("OneBox.SnippetsWindow") {
            window.center()
        }

        super.init(window: window)
        window.contentView = NSHostingView(
            rootView: SnippetsView(viewModel: viewModel) { [weak self] in
                self?.hide()
            }
        )

        // 拖拽改变窗口大小时顺手保存，下次打开保持同样尺寸
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.window?.saveFrame(usingName: "OneBox.SnippetsWindow")
        }

        // Esc 关闭窗口；编辑弹窗打开时 Esc 只关弹窗
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            guard event.keyCode == 53, window.attachedSheet == nil else { return event }
            self.hide()
            return nil
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
        }
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
        }
    }

    func saveFrame() {
        window?.saveFrame(usingName: "OneBox.SnippetsWindow")
    }

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    var isKey: Bool {
        window?.isKeyWindow ?? false
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.post(name: .oneBoxFocusSnippetsSearch, object: nil)
    }

    func hide() {
        window?.saveFrame(usingName: "OneBox.SnippetsWindow")
        window?.orderOut(nil)
    }
}

// MARK: - 编辑弹窗

private struct SnippetEditorSheet: View {
    let snippet: Snippet
    let groupSuggestions: [String]
    let onSave: (String, String, String) -> Void
    let onCancel: () -> Void
    @State private var title: String
    @State private var content: String
    @State private var group: String

    init(
        snippet: Snippet,
        groupSuggestions: [String],
        onSave: @escaping (String, String, String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.snippet = snippet
        self.groupSuggestions = groupSuggestions
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: snippet.title)
        _content = State(initialValue: snippet.content)
        _group = State(initialValue: snippet.groupName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(snippet.id == 0 ? "新建常用语" : "编辑常用语")
                .font(.system(size: 15, weight: .semibold))

            HStack(spacing: 6) {
                TextField("分组（可留空）", text: $group)
                    .textFieldStyle(.roundedBorder)
                if !groupSuggestions.isEmpty {
                    Menu {
                        ForEach(groupSuggestions, id: \.self) { name in
                            Button(name) { group = name }
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 24)
                }
            }

            TextField("标题（留空则显示正文首行）", text: $title)
                .textFieldStyle(.roundedBorder)

            TextEditor(text: $content)
                .font(.system(size: 12))
                .frame(minHeight: 220)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存") { onSave(title, content, group) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 480)
    }
}
