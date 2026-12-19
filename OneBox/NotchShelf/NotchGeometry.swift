import AppKit

/// 一块带物理刘海的屏幕的几何信息（全部是 AppKit 屏幕坐标，原点在左下）。
struct NotchLayout {
    let screen: NSScreen
    /// 物理刘海在屏幕坐标中的矩形
    let notchRect: CGRect
    /// 拖拽触发区：刘海两侧各外扩 60pt、下方外扩 28pt
    let triggerRect: CGRect
}

enum NotchGeometry {
    /// 用系统属性反推刘海尺寸，不硬编码任何机型坐标。
    static func notchSize(on screen: NSScreen) -> CGSize? {
        let top = screen.safeAreaInsets.top
        guard top > 0,
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea else { return nil }
        let width = screen.frame.width - left.width - right.width
        guard width > 8 else { return nil }
        return CGSize(width: width, height: top)
    }

    static func isBuiltIn(_ screen: NSScreen) -> Bool {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return false
        }
        return CGDisplayIsBuiltin(number.uint32Value) == 1
    }

    /// 当前带物理刘海的内置屏；没有（外接屏、合盖模式、无刘海机型）就返回 nil，静默停用。
    static func layout() -> NotchLayout? {
        guard let screen = NSScreen.screens.first(where: { isBuiltIn($0) && notchSize(on: $0) != nil }),
              let size = notchSize(on: screen) else { return nil }
        let frame = screen.frame
        let notch = CGRect(
            x: frame.midX - size.width / 2,
            y: frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        let trigger = CGRect(
            x: notch.minX - 60,
            y: notch.minY - 28,
            width: notch.width + 120,
            height: size.height + 28
        )
        return NotchLayout(screen: screen, notchRect: notch, triggerRect: trigger)
    }
}