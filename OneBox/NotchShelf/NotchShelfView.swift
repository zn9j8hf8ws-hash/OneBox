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

/// 面板里的根视图：收起时只是一块盖住刘海的黑色，展开后向下延伸成暂存架（图标格子 + 玻璃底）。
struct NotchShelfView: View {
    @ObservedObject var controller: NotchShelfController
    @ObservedObject var store: NotchShelfStore
    @AppStorage("notchShelfToneMode") private var toneMode = "auto"
    @State private var toneDark = true

    private var forcedTone: Bool? {
        switch toneMode {
        case "dark": return true
        case "light": return false
        default: return nil
        }
    }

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
            // 玻璃底：默认按壁纸自动判深浅；外观里开了“按真实背景”且有权限就抓真实画面
            AdaptiveGlassSurface(
                mode: .shelf(forcedDark: forcedTone),
                cornerRadius: 22,
                onTone: { dark in
                    if toneDark != dark { toneDark = dark }
                }
            )
            .frame(width: size.width, height: size.height)

            // 只盖住物理刘海那一块（保持纯黑），两侧展开区透出玻璃
            Color.black
                .frame(width: min(controller.notchWidth, size.width), height: notchH)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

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
        .clipShape(BottomRoundedRectangle(radius: 22))
        .overlay(
            BottomRoundedRectangle(radius: 22)
                .stroke(
                    AdaptiveInk.primary(toneDark).opacity(toneDark ? 0.18 : 0.22),
                    lineWidth: 0.6
                )
        )
        .onHover { inside in
            controller.shelfHoverChanged(inside)
        }
        .onReceive(NotificationCenter.default.publisher(for: .oneBoxSettingsChanged)) { _ in
            // 设置变化后重新读一次深浅模式（@AppStorage 自己也会刷新，这里保证立即生效）
            if toneMode == "dark" { toneDark = true }
            if toneMode == "light" { toneDark = false }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("暂存架")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AdaptiveInk.primary(toneDark))
            if controller.receivingCount > 0 {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                Text("正在接收…")
                    .font(.system(size: 10.5))
                    .foregroundStyle(AdaptiveInk.secondary(toneDark))
            }
            Spacer()
            Text("\(store.items.count) 项")
                .font(.system(size: 10.5))
                .foregroundStyle(AdaptiveInk.faint(toneDark))
        }
        .padding(.horizontal, 4)
        .frame(height: 22)
    }

    private var emptyHint: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(AdaptiveInk.faint(toneDark))
            Text("把文件、图片、文字或链接拖到刘海")
                .font(.system(size: 11))
                .foregroundStyle(AdaptiveInk.secondary(toneDark))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 160)
    }

    private var itemGrid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 60, maximum: 60), spacing: 8)],
                spacing: 8
            ) {
                ForEach(store.items.reversed()) { item in
                    NotchIconCell(
                        item: item,
                        image: NotchShelfIcons.image(for: item, store: store, dark: toneDark),
                        badgeImage: NotchShelfIcons.sourceAppBadge(bundleID: item.sourceAppBundleID),
                        title: item.title,
                        isSelected: controller.selectedIDs.contains(item.id),
                        toneDark: toneDark,
                        controller: controller
                    )
                    .frame(width: 60, height: 80)
                }
            }
            .padding(.bottom, 2)
        }
        .frame(maxHeight: 220)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let message = controller.message {
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(toneDark ? Color.orange.opacity(0.95) : Color(red: 0.72, green: 0.30, blue: 0.02))
                    .lineLimit(1)
            } else {
                Text("点选后按空格预览 · 拖到其他应用即可复制")
                    .font(.system(size: 10))
                    .foregroundStyle(AdaptiveInk.faint(toneDark))
                    .lineLimit(1)
            }
            Spacer()
            if !store.items.isEmpty {
                Button {
                    controller.clearShelf()
                } label: {
                    Text("清空")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(AdaptiveInk.secondary(toneDark))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(AdaptiveInk.primary(toneDark).opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 22)
        .padding(.horizontal, 2)
    }
}