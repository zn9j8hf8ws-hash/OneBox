import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct DownloadGridItemView: View {
    let item: DownloadItem
    let isSelected: Bool
    let isMissing: Bool
    let query: String
    let isScrolling: Bool
    let dragFileURLs: [URL]
    let dragMenuEntries: [DragMenuEntry]
    let onActivate: () -> Void
    let onToggleSelection: () -> Void
    @AppStorage("accentColor") private var accentColor = AccentTheme.blue.rawValue
    @AppStorage("dragSuccessAnimation") private var dragSuccessAnimation = true
    @State private var icon: NSImage?
    @State private var bounce = false
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 5) {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    iconView
                        .frame(width: 60, height: 60)
                        .opacity(isMissing ? 0.38 : 1)
                        .scaleEffect(bounce ? 1.12 : 1)
                        .overlay(alignment: .bottomTrailing) {
                            if !isMissing {
                                Image(systemName: "hand.draw")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(Color.black.opacity(0.42))
                                    .frame(width: 19, height: 19)
                                    .background(Circle().fill(Color.white.opacity(0.74)))
                                    .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 0.5))
                                    .offset(x: 4, y: 4)
                                    .help("拖拽文件")
                            }
                        }

                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Circle().fill(accent))
                            .offset(x: 4, y: -4)
                    }
                }

                SearchHighlightedText(
                    text: item.fileName,
                    query: query,
                    accent: accent
                )
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.black.opacity(isMissing ? 0.42 : 0.82))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .top)
            }

            Text(isMissing ? "文件已丢失" : "\(item.sizeText) · \(item.timeText)")
                .font(.system(size: 9.4, weight: .medium))
                .foregroundStyle(isMissing ? Color.red.opacity(0.55) : Color.black.opacity(0.38))
                .lineLimit(1)
        }
        .padding(8)
        .frame(height: 116)
        .oneBoxCard(
            selected: isSelected,
            hovered: isHovered,
            searchHit: isSearchHit,
            accent: accent,
            cornerRadius: 12
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            FileDragSurface(
                fileURLs: dragFileURLs,
                menuEntries: dragMenuEntries,
                onClick: onActivate,
                onHover: { hovering in
                    guard !isScrolling else {
                        isHovered = false
                        return
                    }
                    isHovered = hovering
                },
                onSuccess: triggerBounce
            )
        }
        .overlay(alignment: .topLeading) {
            Button(action: onToggleSelection) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? accent : Color.black.opacity(0.28))
                    .background(Circle().fill(Color.white.opacity(0.76)))
            }
            .buttonStyle(.plain)
            .focusable(false)
            .opacity(isSelected || isHovered ? 1 : 0.62)
            .padding(6)
            .help(isSelected ? "取消选择" : "选择")
        }
        .onChange(of: isScrolling) { scrolling in
            if scrolling { isHovered = false }
        }
        .task(id: item.filePath + "|\(item.modifiedAt.timeIntervalSince1970)") {
            guard !isMissing else {
                icon = nil
                return
            }
            icon = await DownloadIconCache.load(path: item.filePath, modifiedAt: item.modifiedAt)
        }
    }

    @ViewBuilder
    private var iconView: some View {
        if let icon {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "doc.questionmark")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color.black.opacity(0.3))
        }
    }

    private var isSearchHit: Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return false }
        return item.fileName.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            || item.filePath.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private var accent: Color {
        AccentTheme.color(for: accentColor)
    }

    private func triggerBounce() {
        guard dragSuccessAnimation else { return }
        bounce = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.45)) {
                bounce = false
            }
        }
    }
}

private enum DownloadIconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()

    @MainActor
    static func load(path: String, modifiedAt: Date) async -> NSImage? {
        let key = "\(path)|\(modifiedAt.timeIntervalSince1970)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let request = QLThumbnailGenerator.Request(
            fileAt: URL(fileURLWithPath: path),
            size: CGSize(width: 72, height: 72),
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: .thumbnail
        )
        let thumbnailData: Data? = await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                continuation.resume(returning: representation?.nsImage.tiffRepresentation)
            }
        }
        let image = thumbnailData.flatMap(NSImage.init(data:)) ?? fallbackIcon(for: path)
        cache.setObject(
            image,
            forKey: key,
            cost: Int(image.size.width * image.size.height * 4)
        )
        return image
    }

    @MainActor
    private static func fallbackIcon(for path: String) -> NSImage {
        let ext = (path as NSString).pathExtension.lowercased()
        let contentType = ext.isEmpty ? UTType.data : (UTType(filenameExtension: ext) ?? .data)
        return NSWorkspace.shared.icon(for: contentType)
    }
}
