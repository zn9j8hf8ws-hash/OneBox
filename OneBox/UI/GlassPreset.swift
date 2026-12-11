import AppKit
import SwiftUI

/// 五套玻璃视觉预设。数值照搬 `presets.json`（version 1），不在这里改数。
///
/// 三端共用一份参数：Web 端用 backdrop-filter + feDisplacementMap 精确落地，
/// macOS 端因为系统材质拿不到像素，只能近似——`blur` 映射到最接近的一档材质，
/// `refraction*` 映射成边缘带宽与亮度，做不出真形变。
struct GlassPreset: Identifiable, Equatable {

    struct Shadow: Equatable {
        var y: Double
        var blur: Double
        var alpha: Double
    }

    let id: String
    let name: String
    let en: String
    let useCase: String

    var cornerRadius: Double
    var refractionHeight: Double
    var refractionAmount: Double
    var blur: Double
    var saturation: Double
    var chromaticAberration: Double
    var highlightAngle: Double
    var highlightSpecular: Double
    var highlightAmbient: Double
    var edgeLift: Double
    var fillHex: String
    var fillOpacity: Double
    var textHex: String
    var borderWidth: Double
    var borderAlpha: Double
    var grain: Double
    var topSheen: Double
    var shadow: Shadow
    var reducedBlur: Double
    var reducedFillOpacity: Double

    var fill: Color { Self.color(fillHex) }

    /// 系统材质的模糊是离散四档，`blur` 只能挑最接近的一个。
    var material: NSVisualEffectView.Material {
        if id == "midnight" { return .hudWindow }
        if blur <= 6 { return .underWindowBackground }
        if blur <= 10 { return .popover }
        return .menu
    }

    /// 材质本身的不透明度。系统材质的模糊强度不可调，但可以让它「让一点」——
    /// 数值越低，背后画面露出的原始细节越多，观感越透。按 blur 档位近似。
    var materialAlpha: Double {
        switch blur {
        case ..<8: return 0.54
        case ..<12: return 0.78
        default: return 0.93
        }
    }

    /// 减弱透明时不再要模糊，给一档最轻的材质，靠 fillOpacity 压成实底。
    var reducedMaterial: NSVisualEffectView.Material { .underWindowBackground }

    /// 边缘带宽：折射量越大，边缘那条「厚度」越宽（6…12px）。
    var edgeBand: CGFloat {
        guard refractionHeight > 0, refractionAmount > 0 else { return 0 }
        return CGFloat(min(12, 4 + refractionAmount * 0.3))
    }

    /// 边缘亮度基准取晶透的 0.22，其余按比例缩放。
    var edgeBoost: Double {
        guard edgeLift > 0 else { return 0 }
        return min(1.5, max(0.55, edgeLift / 0.22))
    }

    private static func color(_ hex: String) -> Color {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return .clear }
        return Color(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}

enum GlassPresetLibrary {

    static let all: [GlassPreset] = [
        GlassPreset(
            id: "crystal",
            name: "晶透",
            en: "Crystal",
            useCase: "主推默认。最透的一套，玻璃有厚度但不抢字。",
            cornerRadius: 22,
            refractionHeight: 14,
            refractionAmount: 16,
            blur: 6,
            saturation: 135,
            chromaticAberration: 1.6,
            highlightAngle: 45,
            highlightSpecular: 0.5,
            highlightAmbient: 0.38,
            edgeLift: 0.22,
            fillHex: "#E6F2FF",
            fillOpacity: 0.08,
            textHex: "#FAFCFF",
            borderWidth: 1,
            borderAlpha: 0.4,
            grain: 0,
            topSheen: 0,
            shadow: .init(y: 12, blur: 40, alpha: 0.25),
            reducedBlur: 4,
            reducedFillOpacity: 0.86
        ),
        GlassPreset(
            id: "frost",
            name: "雾绒",
            en: "Soft Frost",
            useCase: "强模糊弱折射，加极细颗粒，白天看字最省眼。",
            cornerRadius: 20,
            refractionHeight: 10,
            refractionAmount: 8,
            blur: 14,
            saturation: 120,
            chromaticAberration: 0.6,
            highlightAngle: 45,
            highlightSpecular: 0.34,
            highlightAmbient: 0.5,
            edgeLift: 0.18,
            fillHex: "#F5F3EF",
            fillOpacity: 0.28,
            textHex: "#1A1C22",
            borderWidth: 1,
            borderAlpha: 0.3,
            grain: 1,
            topSheen: 0,
            shadow: .init(y: 10, blur: 32, alpha: 0.18),
            reducedBlur: 6,
            reducedFillOpacity: 0.9
        ),
        GlassPreset(
            id: "midnight",
            name: "深空",
            en: "Midnight",
            useCase: "零折射换性能，深色底撑质感，适合密集信息。",
            cornerRadius: 22,
            refractionHeight: 0,
            refractionAmount: 0,
            blur: 9,
            saturation: 110,
            chromaticAberration: 0,
            highlightAngle: 45,
            highlightSpecular: 0,
            highlightAmbient: 0,
            edgeLift: 0,
            fillHex: "#121826",
            fillOpacity: 0.62,
            textHex: "#ECF2FF",
            borderWidth: 1,
            borderAlpha: 0.22,
            grain: 0,
            topSheen: 0.1,
            shadow: .init(y: 16, blur: 44, alpha: 0.4),
            reducedBlur: 6,
            reducedFillOpacity: 0.9
        ),
        GlassPreset(
            id: "amber",
            name: "琥珀",
            en: "Amber",
            useCase: "暖色纸感，圆角更圆，字用深色，长时间看不累。",
            cornerRadius: 26,
            refractionHeight: 12,
            refractionAmount: 12,
            blur: 10,
            saturation: 105,
            chromaticAberration: 1.0,
            highlightAngle: 45,
            highlightSpecular: 0.3,
            highlightAmbient: 0.42,
            edgeLift: 0.2,
            fillHex: "#F0DDBB",
            fillOpacity: 0.55,
            textHex: "#2E2824",
            borderWidth: 1.5,
            borderAlpha: 0.55,
            grain: 1,
            topSheen: 0,
            shadow: .init(y: 12, blur: 36, alpha: 0.3),
            reducedBlur: 5,
            reducedFillOpacity: 0.9
        ),
        GlassPreset(
            id: "neon",
            name: "霓虹",
            en: "Neon Edge",
            useCase: "折射和彩边拉满，只在需要强调的主面板上用。",
            cornerRadius: 28,
            refractionHeight: 16,
            refractionAmount: 22,
            blur: 9,
            saturation: 160,
            chromaticAberration: 3.0,
            highlightAngle: 45,
            highlightSpecular: 0.55,
            highlightAmbient: 0.45,
            edgeLift: 0.26,
            fillHex: "#E6F2FF",
            fillOpacity: 0.06,
            textHex: "#FFFFFF",
            borderWidth: 2,
            borderAlpha: 0.55,
            grain: 0,
            topSheen: 0.06,
            shadow: .init(y: 18, blur: 50, alpha: 0.45),
            reducedBlur: 4,
            reducedFillOpacity: 0.88
        )
    ]

    static let defaultID = "crystal"

    static var selectedID: String {
        UserDefaults.standard.string(forKey: "glassPreset") ?? defaultID
    }

    static var selected: GlassPreset {
        all.first { $0.id == selectedID } ?? all[0]
    }

    static func preset(id: String) -> GlassPreset {
        all.first { $0.id == id } ?? all[0]
    }
}
