import AppKit
import SwiftUI

/// 底部两个角圆、顶部方角的黑色胶囊形状
struct BottomRoundedRectangle: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = min(radius, rect.width / 2, rect.height / 2)
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

/// 面板里的根视图：收起时只是一块盖住刘海的黑色，展开后向下延伸成暂存架。
struct NotchShelfView: View {
    @ObservedObject var controller: NotchShelfController
    @ObservedObject var store: NotchShelfStore

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                if controller.isExpanded {
                    expandedBody(size: geo.size)
                        .transition(.opacity)
                } else {
                    BottomRoundedRectangle(radius: 8)
                        .fill(Color.black)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .ignoresSafeArea()
    }

    // MARK: - 展开

    private func expandedBody(size: CGSize) -> some View {
        let notchH = controller.notchHeight
        return ZStack(alignment: .top) {
            BottomRoundedRectangle(radius: 22)
                .fill(Color.black)

            VStack(spacing: 8) {
                Color.clear.frame(height: notchH)
                header
                if store.items.isEmpty {
                    emptyHint
                } else {
                    itemGrid
                }
                footer
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .onHover { inside in
            controller.shelfHoverChanged(inside)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("暂存架")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
            if controller.receivingCount > 0 {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                Text("正在接收…")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Text("\(store.items.count) 项")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 4)
        .frame(height: 22)
    }

    private var emptyHint: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text("把文件、图片、文字或链接拖到刘海")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 150)
    }

    private var itemGrid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(minimum: 0), spacing: 8),
                    GridItem(.flexible(minimum: 0), spacing: 8)
                ],
                spacing: 8
            ) {
                ForEach(store.items.reversed()) { item in
                    NotchShelfCard(item: item, controller: controller, store: store)
                }
            }
            .padding(.bottom, 2)
        }
        .frame(maxHeight: 210)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let message = controller.message {
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange.opacity(0.95))
                    .lineLimit(1)
            } else {
                Text("拖到其他应用即可复制出来")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.38))
            }
            Spacer()
            if !store.items.isEmpty {
                Button {
                    controller.clearShelf()
                } label: {
                    Text("清空")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 22)
        .padding(.horizontal, 2)
    }
}

/// 一张暂存卡片。图片显示缩略图，文件显示图标，文字显示摘要，链接显示标题和域名。
struct NotchShelfCard: View {
    let item: NotchShelfItem
    @ObservedObject var controller: NotchShelfController
    @ObservedObject var store: NotchShelfStore
    @State private var hovering = false

    private var isSelected: Bool { controller.selectedIDs.contains(item.id) }

    var body: some View {
        HStack(spacing: 8) {
            icon
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(item.unavailable ? 0.45 : 0.92))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(item.unavailable ? .orange.opacity(0.8) : .white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(height: 64)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(isSelected ? 0.18 : (hovering ? 0.13 : 0.08)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(isSelected ? 0.55 : 0.10), lineWidth: 0.6)
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button {
                    controller.removeItem(item.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.black.opacity(0.65)))
                }
                .buttonStyle(.plain)
                .padding(4)
                .help("移除")
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { inside in
            hovering = inside
            controller.cardHoverChanged(inside: inside)
        }
        .onTapGesture {
            if NSEvent.modifierFlags.contains(.command) {
                controller.toggleSelection(item.id)
            } else {
                controller.openItem(item)
            }
        }
        .help(item.unavailable ? "原文件当前不可访问，点击重新检测" : (item.text ?? item.urlString ?? item.title))
    }

    private var subtitle: String {
        if item.unavailable {
            return item.kind == .file ? "原文件已移动或删除" : "文件缺失"
        }
        switch item.kind {
        case .file:
            return item.detail ?? "文件"
        case .image:
            return item.detail ?? "图片"
        case .text:
            return "文字"
        case .link:
            return item.detail ?? "链接"
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch item.kind {
        case .file:
            if let path = store.filePath(for: item), !item.unavailable {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 32, height: 32)
            } else {
                Image(systemName: "doc.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.4))
            }
        case .image:
            if let url = store.storedURL(for: item),
               !item.unavailable,
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(0.4))
            }
        case .text:
            Image(systemName: "text.alignleft")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.09)))
        case .link:
            Image(systemName: "link")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.09)))
        }
    }
}