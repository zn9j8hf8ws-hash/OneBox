import SwiftUI

struct CapsuleView: View {
    let payload: CapsulePayload
    @AppStorage("accentColor") private var accentColor = AccentTheme.blue.rawValue

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: payload.kind.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(accent.opacity(0.14))
                )

            VStack(alignment: .leading, spacing: 1) {
                Text("已复制 \(payload.kind.title)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.86))
                    .lineLimit(1)
                Text(payload.preview.isEmpty ? payload.sourceApp : payload.preview)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.black.opacity(0.52))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(accent))
        }
        .padding(.horizontal, 12)
        .frame(width: 288, height: 52)
        .background(
            ZStack {
                GlassBackground(material: .hudWindow)
                Color.white.opacity(0.42)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.5), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 12, y: 5)
        .preferredColorScheme(.light)
    }

    private var accent: Color {
        AccentTheme.color(for: accentColor)
    }
}
