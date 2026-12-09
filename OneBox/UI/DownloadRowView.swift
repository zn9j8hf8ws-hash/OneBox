import AppKit
import SwiftUI

struct DownloadRowView: View {
    let item: DownloadItem
    let isSelected: Bool
    @AppStorage("accentColor") private var accentColor = AccentTheme.blue.rawValue

    var body: some View {
        HStack(spacing: 10) {
            icon
                .frame(width: 34, height: 34)
                .opacity(item.fileExists ? 1 : 0.38)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.fileName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.black.opacity(item.fileExists ? 0.86 : 0.4))
                    .lineLimit(1)
                Text(item.secondaryText)
                    .font(.system(size: 11))
                    .foregroundStyle(item.fileExists ? Color.black.opacity(0.46) : Color.red.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.orange)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.2))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? accent.opacity(0.15) : Color.white.opacity(0.18))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isSelected ? accent.opacity(0.34) : Color.white.opacity(0.20), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var icon: some View {
        if item.fileExists {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.filePath))
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "doc.questionmark")
                .font(.system(size: 20))
                .foregroundStyle(Color.black.opacity(0.3))
        }
    }

    private var accent: Color {
        AccentTheme.color(for: accentColor)
    }
}
