import AppKit
import SwiftUI

struct ClipRowView: View {
    let item: ClipItem
    let isSelected: Bool
    let imageStore: ImageStore
    let query: String
    let commandKeyDown: Bool
    let isScrolling: Bool
    let onToggleSelection: () -> Void
    let onActivate: () -> Void
    let onTogglePin: () -> Void
    let onEdit: (() -> Void)?
    let onDelete: () -> Void

    @AppStorage("accentColor") private var accentColor = AccentTheme.blue.rawValue
    @State private var isHovered = false
    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                metadata
                DashedRule()
                    .padding(.vertical, 7)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            selectionControl
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .oneBoxCard(
            selected: isSelected,
            hovered: isHovered,
            searchHit: isSearchHit,
            accent: accent
        )
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onTapGesture(perform: onActivate)
        .onHover {
            guard !isScrolling else {
                isHovered = false
                return
            }
            isHovered = $0
        }
        .onChange(of: isScrolling) { scrolling in
            if scrolling { isHovered = false }
        }
    }

    private var metadata: some View {
        HStack(spacing: 5) {
            SourceAppIconView(
                bundleID: item.sourceBundleID,
                sourceApp: item.displaySourceApp,
                fallbackKind: item.kind,
                accent: accent
            )
            .frame(width: 16, height: 16)

            SearchHighlightedText(
                text: item.displaySourceApp,
                query: query,
                accent: accent
            )
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.56))
            .lineLimit(1)

            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(accent)
            }

            Spacer(minLength: 4)

            ZStack(alignment: .trailing) {
                Text(item.relativeTimeText)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.36))
                    .lineLimit(1)
                    .opacity(isHovered ? 0 : 1)

                HStack(spacing: 2) {
                    actionButton(
                        icon: item.isPinned ? "pin.fill" : "pin",
                        active: item.isPinned,
                        help: item.isPinned ? "取消置顶" : "置顶",
                        action: onTogglePin
                    )
                    if let onEdit {
                        actionButton(
                            icon: "pencil",
                            help: "编辑",
                            action: onEdit
                        )
                    }
                    actionButton(
                        icon: "trash",
                        danger: true,
                        help: "删除",
                        action: onDelete
                    )
                }
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
            }
            .frame(minWidth: 66, alignment: .trailing)
            .animation(.easeOut(duration: 0.15), value: isHovered)
        }
        .frame(height: 20)
    }

    private var selectionControl: some View {
        let visible = isHovered || isSelected || commandKeyDown
        return Button(action: onToggleSelection) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? accent : Color.black.opacity(0.28))
                .frame(width: 16, height: 16)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible)
        .help(isSelected ? "取消选择" : "选择")
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .image:
            imageContent
        case .file:
            fileContent
        case .text, .richText, .url:
            SearchHighlightedText(
                text: searchExcerpt,
                query: query,
                accent: accent
            )
            .font(.system(size: 13.5, weight: .regular))
            .lineSpacing(2.5)
            .lineLimit(3)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var imageContent: some View {
        if let path = item.imagePath {
            ZStack(alignment: .leading) {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 116, alignment: .leading)
                } else {
                    Color.clear
                        .frame(height: 96)
                        .overlay {
                            ProgressView()
                                .controlSize(.small)
                                .opacity(0.35)
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.24))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Color.black.opacity(0.10), lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .clipped()
            .task(id: path) {
                thumbnail = await imageStore.loadThumbnailAsync(path: path)
            }
        } else {
            HStack(spacing: 7) {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 16, weight: .light))
                Text("图片文件已丢失")
                    .font(.system(size: 12))
            }
            .foregroundStyle(Color.black.opacity(0.36))
            .frame(height: 48)
        }
    }

    private var fileContent: some View {
        HStack(spacing: 8) {
            if let first = item.filePaths.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 30, height: 30)
            } else {
                Image(systemName: "doc")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
            }

            VStack(alignment: .leading, spacing: 1) {
                SearchHighlightedText(
                    text: item.filePaths.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "文件",
                    query: query,
                    accent: accent
                )
                .font(.system(size: 13, weight: .regular))
                .lineLimit(2)

                if item.filePaths.count > 1 {
                    Text("另外 \(item.filePaths.count - 1) 个文件")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.black.opacity(0.36))
                }
            }

            Spacer(minLength: 0)
        }
        .frame(minHeight: 34)
    }

    private func actionButton(
        icon: String,
        active: Bool = false,
        danger: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(
                    active
                        ? accent
                        : (danger && isHovered ? Color.red.opacity(0.72) : Color.black.opacity(0.48))
                )
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(help)
    }

    private var searchExcerpt: String {
        let source = fullText
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty,
              let range = source.range(
                of: term,
                options: [.caseInsensitive, .diacriticInsensitive]
              ) else {
            return displayText
        }

        let start = source.index(range.lowerBound, offsetBy: -55, limitedBy: source.startIndex) ?? source.startIndex
        let end = source.index(range.upperBound, offsetBy: 170, limitedBy: source.endIndex) ?? source.endIndex
        var excerpt = String(source[start..<end])
        if start != source.startIndex { excerpt = "…" + excerpt }
        if end != source.endIndex { excerpt += "…" }
        return excerpt
    }

    private var fullText: String {
        item.text.isEmpty ? item.preview : item.text
    }

    private var displayText: String {
        let source = fullText
        guard source.count > 1_600 else { return source }
        return String(source.prefix(1_600)) + "…"
    }

    private var isSearchHit: Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return false }
        let candidates = [
            item.preview,
            item.text,
            item.sourceApp,
            item.filePaths.joined(separator: "\n")
        ]
        return candidates.contains {
            $0.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    private var accent: Color {
        AccentTheme.color(for: accentColor)
    }
}

private struct DashedRule: View {
    var body: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0.5))
                path.addLine(to: CGPoint(x: geometry.size.width, y: 0.5))
            }
            .stroke(
                Color.black.opacity(0.12),
                style: StrokeStyle(lineWidth: 0.5, dash: [3, 3])
            )
        }
        .frame(height: 1)
    }
}

private struct SourceAppIconView: View {
    let bundleID: String?
    let sourceApp: String
    let fallbackKind: ClipKind
    let accent: Color
    @State private var icon: NSImage?

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: fallbackKind.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent.opacity(0.9))
            }
        }
        .task(id: bundleID) {
            icon = SourceAppIconCache.icon(for: bundleID, sourceApp: sourceApp)
        }
    }
}

@MainActor
private enum SourceAppIconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 64
        return cache
    }()

    static func icon(for bundleID: String?, sourceApp: String) -> NSImage? {
        let keyString: String
        if let bundleID, !bundleID.isEmpty {
            keyString = bundleID
        } else {
            keyString = "name:\(sourceApp)"
        }
        let key = keyString as NSString
        if let cached = cache.object(forKey: key) { return cached }

        var path: String?
        if let bundleID, !bundleID.isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            path = url.path
        } else if let runningBundleID = NSWorkspace.shared.runningApplications
            .first(where: { $0.localizedName == sourceApp })?
            .bundleIdentifier,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: runningBundleID) {
            path = url.path
        } else {
            path = NSWorkspace.shared.fullPath(forApplication: sourceApp)
        }
        guard let path else { return nil }
        let image = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(image, forKey: key)
        return image
    }
}
