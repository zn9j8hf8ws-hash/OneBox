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

    var color: Color {
        switch self {
        case .blue: return Color(red: 0.04, green: 0.52, blue: 1.0)
        case .purple: return Color(red: 0.48, green: 0.35, blue: 0.95)
        case .pink: return Color(red: 0.95, green: 0.32, blue: 0.58)
        case .red: return Color(red: 0.94, green: 0.24, blue: 0.25)
        case .orange: return Color(red: 0.98, green: 0.52, blue: 0.12)
        case .green: return Color(red: 0.18, green: 0.68, blue: 0.40)
        case .graphite: return Color(red: 0.35, green: 0.38, blue: 0.43)
        }
    }

    static func color(for rawValue: String) -> Color {
        AccentTheme(rawValue: rawValue)?.color ?? AccentTheme.blue.color
    }
}
