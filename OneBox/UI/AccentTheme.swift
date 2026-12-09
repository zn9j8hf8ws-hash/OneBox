import SwiftUI

enum AccentTheme: String, CaseIterable, Identifiable {
    case blue
    case purple
    case pink
    case red
    case orange
    case green
    case graphite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blue: return "蓝色"
        case .purple: return "紫色"
        case .pink: return "粉色"
        case .red: return "红色"
        case .orange: return "橙色"
        case .green: return "绿色"
        case .graphite: return "石墨"
        }
    }

    /// 深色下统一提亮一点：饱和色压在暗玻璃上会显脏，抬高亮度才立得住
    var color: Color {
        switch self {
        case .blue:
            return AppTheme.dynamic("accentBlue",
                                    light: NSColor(srgbRed: 0.04, green: 0.52, blue: 1.00, alpha: 1),
                                    dark: NSColor(srgbRed: 0.25, green: 0.62, blue: 1.00, alpha: 1))
        case .purple:
            return AppTheme.dynamic("accentPurple",
                                    light: NSColor(srgbRed: 0.48, green: 0.35, blue: 0.95, alpha: 1),
                                    dark: NSColor(srgbRed: 0.62, green: 0.52, blue: 1.00, alpha: 1))
        case .pink:
            return AppTheme.dynamic("accentPink",
                                    light: NSColor(srgbRed: 0.95, green: 0.32, blue: 0.58, alpha: 1),
                                    dark: NSColor(srgbRed: 1.00, green: 0.45, blue: 0.68, alpha: 1))
        case .red:
            return AppTheme.dynamic("accentRed",
                                    light: NSColor(srgbRed: 0.94, green: 0.24, blue: 0.25, alpha: 1),
                                    dark: NSColor(srgbRed: 1.00, green: 0.38, blue: 0.38, alpha: 1))
        case .orange:
            return AppTheme.dynamic("accentOrange",
                                    light: NSColor(srgbRed: 0.98, green: 0.52, blue: 0.12, alpha: 1),
                                    dark: NSColor(srgbRed: 1.00, green: 0.62, blue: 0.24, alpha: 1))
        case .green:
            return AppTheme.dynamic("accentGreen",
                                    light: NSColor(srgbRed: 0.18, green: 0.68, blue: 0.40, alpha: 1),
                                    dark: NSColor(srgbRed: 0.30, green: 0.80, blue: 0.52, alpha: 1))
        case .graphite:
            return AppTheme.dynamic("accentGraphite",
                                    light: NSColor(srgbRed: 0.35, green: 0.38, blue: 0.43, alpha: 1),
                                    dark: NSColor(srgbRed: 0.62, green: 0.65, blue: 0.70, alpha: 1))
        }
    }

    static func color(for rawValue: String) -> Color {
        AccentTheme(rawValue: rawValue)?.color ?? AccentTheme.blue.color
    }
}
