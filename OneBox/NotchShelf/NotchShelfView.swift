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
    /// 暂存架固定为纯黑底 + 白字，不再跟随背景变透明玻璃
    private let toneDark = true

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                if controller.isExpanded || controller.isAnimating {
                    animatedBody(size: geo.size)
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

    // MARK: - 展开（由控制器按动效逐帧驱动）

    private func animatedBody(size: CGSize) -> some View {
        let s = controller.anim
        let contentW = controller.expandedContentWidth
        let contentH = controller.expandedContentHeight
        let bodyW = max(1, s.bodyWidth)
        let bodyH = max(1, s.bodyHeight)

        let panel = ZStack(alignment: .top) {
            BottomRoundedRectangle(radius: s.cornerRadius)
                .fill(Color.black)

            shelfContent(contentW: contentW, contentH: contentH)
                .frame(width: contentW, height: contentH, alignment: .top)
                .scaleEffect(x: s.contentScaleX, y: s.contentScaleY, anchor: .top)
                .offset(y: s.contentOffsetY)
                .opacity(s.contentAlpha)
                .frame(width: bodyW, height: bodyH, alignment: .top)

            // 高光扫过
            if s.glossOpacity > 0.001 {
                LinearGradient(
                    colors: [
                        Color.clear,
                        Color.white.opacity(0.24),
                        Color.white.opacity(0.34),
                        Color.white.opacity(0.24),
                        Color.clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: contentW, height: 150)
                .offset(y: s.glossCenterY - 75)
                .frame(width: bodyW, height: bodyH, alignment: .top)
                .opacity(s.glossOpacity)
            }

            // 卷轴卷边
            if s.rollOpacity > 0.001 {
                RoundedRectangle(cornerRadius: 6.5)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.55),
                                Color.white.opacity(0.14),
                                Color.white.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: max(0, bodyW - 22), height: 13)
                    .offset(y: max(0, bodyH - 13))
                    .opacity(s.rollOpacity)
            }

            // 卡扣亮线
            if s.flashOpacity > 0.001 {
                Capsule()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: max(0, bodyW - 20), height: 2)
                    .shadow(color: Color.white.opacity(0.6), radius: 5)
                    .offset(y: max(0, bodyH - 3))
                    .opacity(s.flashOpacity)
            }
        }
        .frame(width: bodyW, height: bodyH, alignment: .top)
        .clipShape(BottomRoundedRectangle(radius: s.cornerRadius))
        .modifier(InkRevealMask(radius: s.inkRadius))
        .onHover { inside in
            controller.shelfHoverChanged(inside)
        }

        return ZStack(alignment: .top) {
            panel
            // 史莱姆的垂坠小液团 / 飞溅液滴（画在面板下方透明余量里）
            Canvas { context, _ in
                for d in s.drips {
                    let rect = CGRect(x: d.x - d.radius, y: d.y - d.radius, width: d.radius * 2, height: d.radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(.black))
                }
                for p in s.splashes where p.radius > 0.5 {
                    let rect = CGRect(x: p.x - p.radius, y: p.y - p.radius, width: p.radius * 2, height: p.radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(.black))
                }
            }
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    private func shelfContent(contentW: CGFloat, contentH: CGFloat) -> some View {
        let notchH = controller.notchHeight
        return VStack(spacing: 8) {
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
        .frame(width: contentW, height: contentH, alignment: .top)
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
                        animationStyle: controller.animationStyleSetting,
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

/// 墨滴扩散：圆形遮罩从面板顶部中心向外扩散
private struct InkRevealMask: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        if radius > 0 {
            content.mask(alignment: .top) {
                Circle()
                    .frame(width: radius * 2, height: radius * 2)
                    .offset(y: -radius)
            }
        } else {
            content
        }
    }
}