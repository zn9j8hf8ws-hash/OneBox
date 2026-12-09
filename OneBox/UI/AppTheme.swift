import AppKit
import SwiftUI

/// 全局配色令牌。浅色/深色各一套，由系统外观自动解析，界面里不再写字面色值。
///
/// 约定：
/// - 文字、线条、面一律走这里，禁止再写 `Color.white` / `Color.black` / `Color(hex:)`；
/// - 深色下不用纯黑做底，`canvas` 比 `card` 暗一阶，卡片才「浮」得起来；
/// - 所有名字带 dynamic provider，切换外观不需要重建视图。
enum AppTheme {

    static func dynamic(_ name: String, light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: NSColor.Name(name)) { appearance in
            appearance.isDark ? dark : light
        })
    }

    // MARK: 文字（压在玻璃上）

    /// 主标题、当前选中的条目文字
    static let textStrong = dynamic(
        "textStrong",
        light: NSColor.black.withAlphaComponent(0.88),
        dark: NSColor.white.withAlphaComponent(0.94)
    )
    /// 正文
    static let textBody = dynamic(
        "textBody",
        light: NSColor.black.withAlphaComponent(0.60),
        dark: NSColor.white.withAlphaComponent(0.72)
    )
    /// 次要说明
    static let textMuted = dynamic(
        "textMuted",
        light: NSColor.black.withAlphaComponent(0.42),
        dark: NSColor.white.withAlphaComponent(0.52)
    )
    /// 图标、占位符
    static let textFaint = dynamic(
        "textFaint",
        light: NSColor.black.withAlphaComponent(0.28),
        dark: NSColor.white.withAlphaComponent(0.34)
    )
    /// 极淡装饰（分隔小点、空态图标）
    static let textGhost = dynamic(
        "textGhost",
        light: NSColor.black.withAlphaComponent(0.16),
        dark: NSColor.white.withAlphaComponent(0.20)
    )

    // MARK: 线条

    static let hairline = dynamic(
        "hairline",
        light: NSColor.black.withAlphaComponent(0.10),
        dark: NSColor.white.withAlphaComponent(0.13)
    )
    static let hairlineSoft = dynamic(
        "hairlineSoft",
        light: NSColor.black.withAlphaComponent(0.06),
        dark: NSColor.white.withAlphaComponent(0.09)
    )

    // MARK: 面（玻璃上的半透明片）

    /// 行内小药丸、图标底托
    static let chipFill = dynamic(
        "chipFill",
        light: NSColor.white.withAlphaComponent(0.15),
        dark: NSColor.white.withAlphaComponent(0.13)
    )
    static let chipFillStrong = dynamic(
        "chipFillStrong",
        light: NSColor.white.withAlphaComponent(0.22),
        dark: NSColor.white.withAlphaComponent(0.18)
    )
    /// 极淡的整块底（底部工具条一类）
    static let fillFaint = dynamic(
        "fillFaint",
        light: NSColor.white.withAlphaComponent(0.03),
        dark: NSColor.white.withAlphaComponent(0.025)
    )
    /// 输入框、搜索框底
    static let fieldFill = dynamic(
        "fieldFill",
        light: NSColor.white.withAlphaComponent(0.96),
        dark: NSColor(srgbRed: 0.19, green: 0.19, blue: 0.20, alpha: 0.94)
    )

    // MARK: 玻璃

    /// 冷调底板：压住壁纸花纹，纯白桌面下发灰
    static let glassBase = dynamic(
        "glassBase",
        light: NSColor(srgbRed: 240 / 255, green: 243 / 255, blue: 248 / 255, alpha: 0.18),
        dark: NSColor.black.withAlphaComponent(0.24)
    )
    static let glassTop = dynamic(
        "glassTop",
        light: NSColor.white.withAlphaComponent(0.38),
        dark: NSColor(srgbRed: 38 / 255, green: 42 / 255, blue: 52 / 255, alpha: 0.72)
    )
    static let glassBottom = dynamic(
        "glassBottom",
        light: NSColor(srgbRed: 242 / 255, green: 245 / 255, blue: 250 / 255, alpha: 0.26),
        dark: NSColor(srgbRed: 24 / 255, green: 27 / 255, blue: 34 / 255, alpha: 0.82)
    )
    /// 外轮廓
    static let windowOutline = dynamic(
        "windowOutline",
        light: NSColor(srgbRed: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.09),
        dark: NSColor.black.withAlphaComponent(0.45)
    )
    /// 内层折射高光（贴边框内侧 1pt）
    static let innerTop = dynamic(
        "innerTop",
        light: NSColor.white.withAlphaComponent(0.95),
        dark: NSColor.white.withAlphaComponent(0.28)
    )
    static let innerBottom = dynamic(
        "innerBottom",
        light: NSColor.white.withAlphaComponent(0.30),
        dark: NSColor.white.withAlphaComponent(0.06)
    )

    // MARK: 卡片

    static let cardFill = dynamic(
        "cardFill",
        light: NSColor.white.withAlphaComponent(0.48),
        dark: NSColor.white.withAlphaComponent(0.10)
    )
    static let cardEdge = dynamic(
        "cardEdge",
        light: NSColor.white.withAlphaComponent(0.90),
        dark: NSColor.white.withAlphaComponent(0.18)
    )
    static let shadowTight = dynamic(
        "shadowTight",
        light: NSColor.black.withAlphaComponent(0.06),
        dark: NSColor.black.withAlphaComponent(0.30)
    )
    static let shadowWide = dynamic(
        "shadowWide",
        light: NSColor(srgbRed: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.10),
        dark: NSColor.black.withAlphaComponent(0.40)
    )

    /// 展开卡片底：比整窗玻璃更实，长文本压上去才不晃眼
    static let cardSurface = dynamic(
        "cardSurface",
        light: NSColor.white.withAlphaComponent(0.94),
        dark: NSColor(srgbRed: 0.172, green: 0.172, blue: 0.180, alpha: 0.98)
    )

    // MARK: 常用语 / 列表内面

    /// 浅灰画布：代码块、展开卡片内的多行区
    static let canvasFill = dynamic(
        "canvasFill",
        light: NSColor(srgbRed: 0xF8 / 255, green: 0xFA / 255, blue: 0xFC / 255, alpha: 1),
        dark: NSColor(srgbRed: 0.137, green: 0.137, blue: 0.145, alpha: 1)
    )
    /// 悬停底色
    static let hoverFill = dynamic(
        "hoverFill",
        light: NSColor(srgbRed: 0xF1 / 255, green: 0xF5 / 255, blue: 0xF9 / 255, alpha: 1),
        dark: NSColor.white.withAlphaComponent(0.07)
    )
    /// 斑马纹：浅色靠一层薄白，深色靠一层更薄的白，只给边界感
    static let stripeFill = dynamic(
        "stripeFill",
        light: NSColor.white.withAlphaComponent(0.55),
        dark: NSColor.white.withAlphaComponent(0.035)
    )
    /// 分组头（吸顶，需要挡住滚动内容）
    static let groupHeaderFill = dynamic(
        "groupHeaderFill",
        light: NSColor(srgbRed: 0xF8 / 255, green: 0xFA / 255, blue: 0xFC / 255, alpha: 0.88),
        dark: NSColor(srgbRed: 0.145, green: 0.145, blue: 0.157, alpha: 0.94)
    )

    // MARK: 品牌与语义色

    static let brand = dynamic(
        "brand",
        light: NSColor(srgbRed: 0x25 / 255, green: 0x63 / 255, blue: 0xEB / 255, alpha: 1),
        dark: NSColor(srgbRed: 0x3B / 255, green: 0x82 / 255, blue: 0xF6 / 255, alpha: 1)
    )
    static let brandDeep = dynamic(
        "brandDeep",
        light: NSColor(srgbRed: 0x1D / 255, green: 0x4E / 255, blue: 0xD8 / 255, alpha: 1),
        dark: NSColor(srgbRed: 0x93 / 255, green: 0xC5 / 255, blue: 0xFD / 255, alpha: 1)
    )
    static let brandSoft = dynamic(
        "brandSoft",
        light: NSColor(srgbRed: 0xEF / 255, green: 0xF6 / 255, blue: 0xFF / 255, alpha: 1),
        dark: NSColor(srgbRed: 0x3B / 255, green: 0x82 / 255, blue: 0xF6 / 255, alpha: 0.22)
    )
    static let redInk = dynamic(
        "redInk",
        light: NSColor(srgbRed: 0xDC / 255, green: 0x26 / 255, blue: 0x26 / 255, alpha: 1),
        dark: NSColor(srgbRed: 0xF8 / 255, green: 0x71 / 255, blue: 0x71 / 255, alpha: 1)
    )
    static let redSoft = dynamic(
        "redSoft",
        light: NSColor(srgbRed: 0xFE / 255, green: 0xF2 / 255, blue: 0xF2 / 255, alpha: 1),
        dark: NSColor(srgbRed: 1.0, green: 0.28, blue: 0.28, alpha: 0.16)
    )
    static let pillBg = dynamic(
        "pillBg",
        light: NSColor(srgbRed: 0xE0 / 255, green: 0xE7 / 255, blue: 0xFF / 255, alpha: 1),
        dark: NSColor(srgbRed: 0x63 / 255, green: 0x66 / 255, blue: 0xF1 / 255, alpha: 0.30)
    )
    static let pillInk = dynamic(
        "pillInk",
        light: NSColor(srgbRed: 0x43 / 255, green: 0x38 / 255, blue: 0xCA / 255, alpha: 1),
        dark: NSColor(srgbRed: 0xA5 / 255, green: 0xB4 / 255, blue: 0xFC / 255, alpha: 1)
    )
    /// 强调色按钮上的文字
    static let onAccent = Color.white

    // MARK: 可调玻璃的换算

    /// 「白底透明度」：浅色叠白、深色叠黑，数值越大越不透明
    static func glassVeil(_ opacity: Double) -> Color {
        dynamic(
            "glassVeil",
            light: NSColor.white,
            dark: NSColor.black
        )
        .opacity(max(0, min(1, opacity)))
    }

    /// 「玻璃高光」左上角那层
    static func glassSheen(_ intensity: Double) -> Color {
        dynamic(
            "glassSheen",
            light: NSColor.white,
            dark: NSColor.white
        )
        .opacity(max(0, min(1, intensity)) * 0.16)
    }

    /// 玻璃高光里混的强调色
    static func glassTint(_ intensity: Double, accent: Color) -> Color {
        accent.opacity(max(0, min(1, intensity)) * 0.035)
    }

}

extension NSAppearance {
    var isDark: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}
