import AppKit
import SwiftUI

/// 系统毛玻璃。深色壁纸下退化成暗玻璃、浅色下是亮玻璃，全靠 `.underWindowBackground` 跟随外观。
struct GlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

/// 整窗玻璃底板：模糊底 → 冷调底板 → 受光渐变 → （减弱透明时）一层 30% 实底纱。
///
/// 顺序不能换。底板压住壁纸花纹，渐变让玻璃有厚度，实底纱只在辅助功能要求减弱透明时出现，
/// 且只加 30%，保留「看得出是玻璃」。
struct GlassBackdrop: View {
    var body: some View {
        ZStack {
            GlassBackground()
            AppTheme.glassBase
            LinearGradient(
                colors: [AppTheme.glassTop, AppTheme.glassBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if AppearanceRuntime.veilAlpha > 0 {
                Color(nsColor: .windowBackgroundColor)
                    .opacity(AppearanceRuntime.veilAlpha)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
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
