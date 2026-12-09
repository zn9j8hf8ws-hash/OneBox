import AppKit
import SwiftUI

struct GlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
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
                        .fill(Color.white.opacity(hovered ? 0.22 : 0.15))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(selected ? accent.opacity(0.12) : Color.clear)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        selected
                            ? accent.opacity(0.55)
                            : (searchHit ? accent.opacity(0.48) : Color.black.opacity(0.10)),
                        lineWidth: selected || searchHit ? 0.9 : 0.5
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.50), Color.white.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
            }
            .shadow(
                color: Color.black.opacity(hovered ? 0.10 : 0.055),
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
