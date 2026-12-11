import AppKit
import SwiftUI

/// 系统毛玻璃。深色壁纸下退化成暗玻璃、浅色下是亮玻璃，全靠 `.underWindowBackground` 跟随外观。
struct GlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    /// 强调态会把材质压得更实（0.2.0 时代为了让字更清楚开的），
    /// 现在透不透由预设决定，底板一律不强调。
    var emphasized: Bool = false
    /// 材质整体浓度，1 为系统原样。低于 1 会让背后的原始画面透上来。
    var opacity: Double = 1

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = emphasized
        view.alphaValue = opacity
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.isEmphasized = emphasized
        nsView.alphaValue = opacity
    }
}

/// 整窗玻璃底板：系统模糊 → 预设染色 → 定向高光 → 顶部亮带 → 颗粒 → 四层伪造边缘。
///
/// 参数全部来自 `GlassPreset`（即 presets.json）。系统材质的像素由 WindowServer 合成，
/// App 读不到，做不出真折射，所以 `refraction*` 只能折算成边缘的带宽与亮度——
/// 这是 macOS 15 上的上限，不是省事。
struct GlassBackdrop: View {
    var cornerRadius: CGFloat = 18
    var preset: GlassPreset = GlassPresetLibrary.selected

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let reduced = AppearanceRuntime.isReduceTransparencyOn
        let fillOpacity = reduced ? preset.reducedFillOpacity : preset.fillOpacity

        ZStack {
            GlassBackground(
                material: reduced ? preset.reducedMaterial : preset.material,
                opacity: reduced ? 1 : preset.materialAlpha
            )

            preset.fill.opacity(fillOpacity)

            if reduced {
                // 减弱透明：边缘只留一道极淡的描边，其余全部收掉
                shape.strokeBorder(.white.opacity(0.10), lineWidth: 0.6)
            } else {
                specular
                if preset.topSheen > 0 { topSheenLayer }
                if preset.grain > 0 { GrainOverlay() }
                if preset.edgeBand > 0 {
                    GlassEdgeOverlay(shape: shape, preset: preset)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// 左上到右下的定向高光，角度按预设固定 45°
    private var specular: some View {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(preset.highlightSpecular * 0.42), location: 0),
                .init(color: .white.opacity(preset.highlightSpecular * 0.10), location: 0.26),
                .init(color: .clear, location: 0.55)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// 顶部亮带，只有深空和霓虹给了值
    private var topSheenLayer: some View {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(preset.topSheen), location: 0),
                .init(color: .clear, location: 0.34)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// 伪造边缘共四小层，骗的是「玻璃有厚度」这件事，不是形变。
private struct GlassEdgeOverlay: View {
    let shape: RoundedRectangle
    let preset: GlassPreset

    var body: some View {
        let boost = preset.edgeBoost
        let band = preset.edgeBand

        ZStack {
            // 一、最外一圈：左上受光、右下背光
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        .white.opacity(min(1, preset.borderAlpha) * 0.55 * boost),
                        .black.opacity(0.15 * boost)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: preset.borderWidth
            )

            // 二、往内 band 的透光：玻璃的厚度
            shape.inset(by: preset.borderWidth)
                .strokeBorder(.white.opacity(0.09 * boost), lineWidth: band)
                .blur(radius: band * 0.42)

            // 三、内侧 1px 暗线：厚度感最有效的一层
            shape.inset(by: band)
                .strokeBorder(.black.opacity(0.12 * boost), lineWidth: 1)
                .blur(radius: 0.35)

            // 四、顶部 30% 高度的一道白色渐变
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.14 * boost), location: 0),
                        .init(color: .clear, location: 0.3)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }
}

/// 极细颗粒，只有雾绒和琥珀开。整块铺一次，避免逐帧算噪声。
private struct GrainOverlay: View {
    var body: some View {
        Image(nsImage: GrainTexture.image)
            .resizable(resizingMode: .tile)
            .opacity(0.055)
            .blendMode(.overlay)
    }
}

private enum GrainTexture {
    static let image: NSImage = {
        let side = 128
        let image = NSImage(size: NSSize(width: side, height: side))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return image }
        for y in 0..<side {
            for x in 0..<side {
                let value = CGFloat.random(in: 0...1)
                rep.setColor(NSColor(white: value, alpha: 1), atX: x, y: y)
            }
        }
        image.addRepresentation(rep)
        return image
    }()
}

struct SearchHighlightedText: View {
    let text: String
    let query: String
    let accent: Color

    var body: some View {
        highlighted
    }

    private var highlighted: Text {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return Text(text) }

        var result = Text("")
        var cursor = text.startIndex
        while cursor < text.endIndex,
              let range = text.range(
                of: term,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: cursor..<text.endIndex
              ) {
            if cursor < range.lowerBound {
                result = result + Text(String(text[cursor..<range.lowerBound]))
            }
            result = result + Text(String(text[range]))
                .foregroundColor(accent)
                .fontWeight(.semibold)
            cursor = range.upperBound
        }
        if cursor < text.endIndex {
            result = result + Text(String(text[cursor...]))
        }
        return result
    }
}

private struct OneBoxCardModifier: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let searchHit: Bool
    let accent: Color
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(hovered ? AppTheme.chipFillStrong : AppTheme.chipFill)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(selected ? accent.opacity(0.14) : Color.clear)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        selected
                            ? accent.opacity(0.55)
                            : (searchHit ? accent.opacity(0.48) : AppTheme.hairline),
                        lineWidth: selected || searchHit ? 0.9 : 0.5
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [AppTheme.cardEdge, AppTheme.cardEdge.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
            }
            .shadow(
                color: AppTheme.shadowWide.opacity(hovered ? 1 : 0.6),
                radius: hovered ? 9 : 4,
                x: 0,
                y: hovered ? 4 : 1.5
            )
            .shadow(
                color: searchHit ? accent.opacity(0.22) : Color.clear,
                radius: searchHit ? 8 : 0
            )
            .offset(y: hovered ? -1.5 : 0)
            .animation(.easeOut(duration: 0.18), value: hovered)
    }
}

extension View {
    func oneBoxCard(
        selected: Bool,
        hovered: Bool,
        searchHit: Bool = false,
        accent: Color,
        cornerRadius: CGFloat = 13
    ) -> some View {
        modifier(
            OneBoxCardModifier(
                selected: selected,
                hovered: hovered,
                searchHit: searchHit,
                accent: accent,
                cornerRadius: cornerRadius
            )
        )
    }
}
