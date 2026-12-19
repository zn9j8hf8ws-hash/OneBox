import CoreGraphics
import Foundation

/// 刘海暂存架的展开 / 收起动效（设置里可切换，键名 notchShelfAnimation）
enum NotchShelfAnimationStyle: String, CaseIterable, Identifiable {
    case slime
    case squeeze
    case unroll
    case ink
    case snap

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .slime: return "史莱姆垂坠"
        case .squeeze: return "高光挤压"
        case .unroll: return "卷轴展开"
        case .ink: return "墨滴扩散"
        case .snap: return "卡扣吸附"
        }
    }

    var summary: String {
        switch self {
        case .slime:
            return "像黑色粘液往下垂坠、带着小粘液团晃动；文件落进来会被砸扁再弹回并溅出粘液滴。"
        case .squeeze:
            return "窗口利落展开，内容从 90% 高度弹到 100%，同时一道淡高光从上往下扫过。"
        case .unroll:
            return "一条带柔光的卷边领着头平滑向下铺开，内容跟着从上往下露出来。"
        case .ink:
            return "黑色从刘海中心呈圆形向外晕开铺满面板，收起时重新收圆缩回刘海。"
        case .snap:
            return "先快速拉下，最后轻轻锁紧并闪一条细亮线，干净利落不来回弹。"
        }
    }

    static var current: NotchShelfAnimationStyle {
        let raw = UserDefaults.standard.string(forKey: "notchShelfAnimation") ?? ""
        return NotchShelfAnimationStyle(rawValue: raw) ?? .slime
    }
}

struct NotchShelfDrip: Equatable {
    var x: CGFloat
    var y: CGFloat
    var radius: CGFloat
}

struct NotchShelfSplash: Equatable {
    var x: CGFloat
    var y: CGFloat
    var radius: CGFloat
}

/// 每一帧的界面状态（面板顶部为坐标原点，y 向下）
struct NotchShelfAnimSnapshot: Equatable {
    var bodyWidth: CGFloat = 0
    var bodyHeight: CGFloat = 0
    var cornerRadius: CGFloat = 8
    var contentAlpha: CGFloat = 0
    var contentOffsetY: CGFloat = 0
    var contentScaleX: CGFloat = 1
    var contentScaleY: CGFloat = 1
    var glossOpacity: CGFloat = 0
    var glossCenterY: CGFloat = 0
    var rollOpacity: CGFloat = 0
    var flashOpacity: CGFloat = 0
    var inkRadius: CGFloat = 0
    var drips: [NotchShelfDrip] = []
    var splashes: [NotchShelfSplash] = []
}