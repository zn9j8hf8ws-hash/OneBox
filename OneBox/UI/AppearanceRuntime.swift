import AppKit

/// 外观设置落到进程上：主题（浅 / 深 / 跟随系统）与「减弱透明」。
///
/// 单独一个入口，是因为启动时和每次设置变更后都要重算一遍，
/// 主窗口、常用语、设置、复制胶囊读的是同一份结果。
enum AppearanceRuntime {

    enum Theme: String, CaseIterable, Identifiable {
        case system
        case light
        case dark

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: return "跟随系统"
            case .light: return "浅色"
            case .dark: return "深色"
            }
        }
    }

    enum ReduceTransparency: String, CaseIterable, Identifiable {
        case system
        case always
        case never

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: return "跟随系统"
            case .always: return "始终开启"
            case .never: return "始终关闭"
            }
        }
    }

    static var theme: Theme {
        Theme(rawValue: UserDefaults.standard.string(forKey: "appearanceTheme") ?? "") ?? .system
    }

    static var reduceTransparencyMode: ReduceTransparency {
        ReduceTransparency(rawValue: UserDefaults.standard.string(forKey: "reduceTransparency") ?? "") ?? .system
    }

    /// 设置 + 系统辅助功能一起判
    static var isReduceTransparencyOn: Bool {
        switch reduceTransparencyMode {
        case .always: return true
        case .never: return false
        case .system: return NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        }
    }

    /// 减弱透明时压在玻璃上的那层实底：保留模糊，只加 30%，不是换成灰块
    static var veilAlpha: Double { isReduceTransparencyOn ? 0.30 : 0 }

    /// 主题写进 NSApp.appearance；system 传 nil，交给系统
    static func apply() {
        switch theme {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .system: NSApp.appearance = nil
        }
    }
}
