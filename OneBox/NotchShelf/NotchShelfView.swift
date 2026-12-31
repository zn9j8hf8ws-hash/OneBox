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
    @State private var marqueeStart: CGPoint?
    @State private var marqueeCurrent: CGPoint?
    @State private var cellFrames: [UUID: CGRect] = [:]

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
            ZStack(alignment: .topLeading) {
                ShelfMarqueeCatcher(
                    onChanged: { start, current in
                        marqueeStart = start
                        marqueeCurrent = current
                    },
                    onEnded: { start, current, additive in
                        defer {
                            marqueeStart = nil
                            marqueeCurrent = nil
                        }
                        let rect = CGRect(
                            x: min(start.x, current.x),
                            y: min(start.y, current.y),
                            width: abs(current.x - start.x),
                            height: abs(current.y - start.y)
                        )
                        guard rect.width > 3 || rect.height > 3 else { return }
                        let hits = Set(cellFrames.filter { rect.intersects($0.value) }.map(\.key))
                        controller.selectFromMarquee(ids: hits, additive: additive)
                    },
                    onCancelled: {
                        marqueeStart = nil
                        marqueeCurrent = nil
                    }
                )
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
                        .background(
                            GeometryReader { geometry in
                                Color.clear.preference(
                                    key: ShelfCellFrameKey.self,
                                    value: [item.id: geometry.frame(in: .named("shelf-grid"))]
                                )
                            }
                        )
                    }
                }
                .padding(.bottom, 2)
                if let rect = marqueeRect {
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .overlay(Rectangle().stroke(Color.white.opacity(0.55), lineWidth: 1))
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
            .coordinateSpace(name: "shelf-grid")
            .onPreferenceChange(ShelfCellFrameKey.self) { cellFrames = $0 }
        }
        .frame(height: 220)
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
            if !controller.selectedIDs.isEmpty {
                Button {
                    controller.clearItems(controller.selectedIDs)
                } label: {
                    Text("清除所选（\(controller.selectedIDs.count)）")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(AdaptiveInk.secondary(toneDark))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(AdaptiveInk.primary(toneDark).opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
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

private struct ShelfMarqueeCatcher: NSViewRepresentable {
    let onChanged: (CGPoint, CGPoint) -> Void
    let onEnded: (CGPoint, CGPoint, Bool) -> Void
    let onCancelled: () -> Void

    func makeNSView(context: Context) -> MarqueeCatcherNSView {
        let view = MarqueeCatcherNSView()
        view.onChanged = onChanged
        view.onEnded = onEnded
        view.onCancelled = onCancelled
        return view
    }

    func updateNSView(_ nsView: MarqueeCatcherNSView, context: Context) {
        nsView.onChanged = onChanged
        nsView.onEnded = onEnded
        nsView.onCancelled = onCancelled
    }
}

/// 图标区空白处的原生鼠标捕获层：不依赖 SwiftUI 手势，非激活面板第一次点击也能直接拉框选
private final class MarqueeCatcherNSView: NSView {
    var onChanged: ((CGPoint, CGPoint) -> Void)?
    var onEnded: ((CGPoint, CGPoint, Bool) -> Void)?
    var onCancelled: (() -> Void)?

    private var startPoint: CGPoint?
    private var isDragging = false
    private static var trackingOwnMouse = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 只在空白处响应自己的左键拖动；外部文件拖入时返回 nil，让宿主视图继续当拖放目标
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point), let event = NSApp.currentEvent else { return nil }
        switch event.type {
        case .leftMouseDown, .leftMouseUp:
            return self
        case .leftMouseDragged where Self.trackingOwnMouse:
            return self
        default:
            return nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        Self.trackingOwnMouse = true
        isDragging = false
        startPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        guard isDragging || hypot(current.x - start.x, current.y - start.y) >= 4 else { return }
        isDragging = true
        onChanged?(start, current)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            startPoint = nil
            isDragging = false
            Self.trackingOwnMouse = false
        }
        guard let start = startPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        if isDragging {
            let flags = event.modifierFlags
            let additive = flags.contains(.command) || flags.contains(.shift)
            onEnded?(start, current, additive)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            Self.trackingOwnMouse = false
            startPoint = nil
            isDragging = false
            onCancelled?()
        }
    }
}

private struct ShelfCellFrameKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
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