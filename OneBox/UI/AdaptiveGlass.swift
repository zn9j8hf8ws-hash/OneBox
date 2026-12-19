import AppKit
import CoreGraphics
import CoreImage
import SwiftUI

#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif

/// 底片明暗判定与两套色调参数。阈值、滞回区间、墨色、烟熏色照搬 looklook 工具栏
/// （`ToolbarTone` / `BackdropToneGate`），那边已经用实拍验证过。
enum BackdropTone {
    /// 低于它 → 深底模式（深色玻璃 + 白字）
    static let darkEnter: Double = 118
    /// 高于它 → 浅底模式（浅色玻璃 + 深墨字）
    static let lightEnter: Double = 138
    /// 第一次见到画面时的分界（滞回区间中点）
    static let initialCut: Double = 128

    /// 浅底上的墨色：压在白玻璃上约 12:1，不用纯黑
    static let inkDark = NSColor(srgbRed: 29 / 255, green: 29 / 255, blue: 31 / 255, alpha: 1)
    static let inkDarkSoft = NSColor(srgbRed: 29 / 255, green: 29 / 255, blue: 31 / 255, alpha: 0.72)
    static let inkDarkFaint = NSColor(srgbRed: 29 / 255, green: 29 / 255, blue: 31 / 255, alpha: 0.5)

    static let inkLight = NSColor.white.withAlphaComponent(0.92)
    static let inkLightSoft = NSColor.white.withAlphaComponent(0.72)
    static let inkLightFaint = NSColor.white.withAlphaComponent(0.5)

    /// 深底套件的烟熏纱
    static let smoke = NSColor(srgbRed: 22 / 255, green: 25 / 255, blue: 32 / 255, alpha: 1)
    static let smokeAlpha: CGFloat = 0.36
    static let darkSheenTop: CGFloat = 0.16
    static let darkSheenBottom: CGFloat = 0.04

    /// 浅底套件的白色光泽
    static let lightSheenTop: CGFloat = 0.30
    static let lightSheenBottom: CGFloat = 0.05

    /// 浅底兜底冷白纱
    static let veilColor = NSColor(srgbRed: 248 / 255, green: 250 / 255, blue: 253 / 255, alpha: 1)
    static let veilCeiling: Double = 160
    static let veilMax: CGFloat = 0.16

    static func luminance(red: Double, green: Double, blue: Double) -> Double {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    static func veilAlpha(for luminance: Double) -> CGFloat {
        guard luminance < veilCeiling else { return 0 }
        let ratio = (veilCeiling - max(0, luminance)) / veilCeiling
        return veilMax * CGFloat(max(0, min(1, ratio)))
    }
}

/// 带滞回的明暗闸门：避免背景亮度在临界值附近抖动时色调来回闪
struct BackdropToneGate {
    private(set) var isDarkBackdrop: Bool?

    mutating func resolve(luminance: Double) -> Bool {
        let next: Bool
        if let current = isDarkBackdrop {
            if luminance < BackdropTone.darkEnter {
                next = true
            } else if luminance > BackdropTone.lightEnter {
                next = false
            } else {
                next = current
            }
        } else {
            next = luminance < BackdropTone.initialCut
        }
        isDarkBackdrop = next
        return next
    }
}

/// 底片的裁剪、模糊与亮度测量。
enum BackdropSampling {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// 压到 16×8 取平均亮度（0–255），够判定用
    static func meanLuminance(of cgImage: CGImage) -> Double {
        let w = 16, h = 8
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 128 }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            sum += BackdropTone.luminance(
                red: Double(pixels[i]),
                green: Double(pixels[i + 1]),
                blue: Double(pixels[i + 2])
            )
        }
        return sum / Double(w * h)
    }

    static func blurred(cgImage: CGImage, radius: CGFloat) -> CGImage? {
        guard radius > 0, let filter = CIFilter(name: "CIGaussianBlur") else { return cgImage }
        let input = CIImage(cgImage: cgImage)
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return ciContext.createCGImage(output, from: input.extent)
    }

    /// 窗口在 Quartz 全局坐标（左上原点、y 向下）里的位置
    static func quartzRect(for window: NSWindow) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let f = window.frame
        return CGRect(
            x: f.minX,
            y: primaryHeight - f.maxY,
            width: f.width,
            height: f.height
        )
    }

    private static let wallpaperLock = NSLock()
    private static var wallpaperCache: [String: (modified: Date?, image: CGImage)] = [:]

    private static func cachedWallpaper(url: URL) -> CGImage? {
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        wallpaperLock.lock()
        defer { wallpaperLock.unlock() }
        guard let entry = wallpaperCache[url.path], entry.modified == modified else { return nil }
        return entry.image
    }

    private static func cacheWallpaper(_ image: CGImage, url: URL) {
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        wallpaperLock.lock()
        wallpaperCache[url.path] = (modified, image)
        wallpaperLock.unlock()
    }

    /// 从当前屏幕的桌面壁纸里裁出目标区域、模糊并量亮度。
    /// 不需要任何额外权限；局限是只反映壁纸，不反映盖在后面的窗口。
    static func wallpaperBackdrop(
        for window: NSWindow,
        quartzRect: CGRect,
        blurRadius: CGFloat = 16
    ) -> (image: NSImage, luminance: Double)? {
        guard let screen = window.screen ?? NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let cg: CGImage
        if let cached = cachedWallpaper(url: url) {
            cg = cached
        } else {
            guard let wallpaper = NSImage(contentsOf: url),
                  let loaded = wallpaper.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            cacheWallpaper(loaded, url: url)
            cg = loaded
        }

        let screenFrame = screen.frame
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screenFrame.height
        let screenQuartzY = primaryHeight - screenFrame.maxY
        let localX = quartzRect.minX - screenFrame.minX
        let localY = quartzRect.minY - screenQuartzY
        let localW = quartzRect.width
        let localH = quartzRect.height
        guard localW > 0, localH > 0 else { return nil }

        // 壁纸按「填满屏幕、居中裁切」近似
        let imgW = CGFloat(cg.width), imgH = CGFloat(cg.height)
        let scale = max(screenFrame.width / imgW, screenFrame.height / imgH)
        let displayedW = imgW * scale
        let displayedH = imgH * scale
        let offX = (displayedW - screenFrame.width) / 2
        let offY = (displayedH - screenFrame.height) / 2

        let pxRect = CGRect(
            x: (offX + localX) / scale,
            y: (offY + localY) / scale,
            width: localW / scale,
            height: localH / scale
        ).integral.intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))
        guard pxRect.width >= 1, pxRect.height >= 1,
              let cropped = cg.cropping(to: pxRect) else { return nil }

        let blurRadiusPx = max(4, blurRadius / max(scale, 0.01))
        let blurred = blurred(cgImage: cropped, radius: blurRadiusPx) ?? cropped
        let luminance = meanLuminance(of: cropped)
        return (NSImage(cgImage: blurred, size: NSSize(width: localW, height: localH)), luminance)
    }
}

/// 全软件「按真实背景自动调玻璃深浅」开关（外观页）。
/// 需要屏幕录制权限；未授权时 always falls back to 预设玻璃。
enum AdaptiveGlassSetting {
    static let defaultsKey = "adaptiveBackdropGlassEnabled"

    static var isSettingOn: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// 设置开着并且真的拿到了权限，才走真实背景
    static var isActive: Bool {
        isSettingOn && hasScreenRecordingPermission
    }

    /// 打开开关时调用：没权限就弹系统授权提示（只弹一次由系统控制）
    @discardableResult
    static func requestPermissionIfNeeded() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        return CGRequestScreenCaptureAccess()
    }

    static func openScreenRecordingSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        ) else { return }
        NSWorkspace.shared.open(url)
    }
}

/// 单次抓取窗口所在屏幕区域 → 裁剪 → 模糊 → 量亮度。只在窗口出现 / 移动结束后抓一次，不持续录屏。
enum AdaptiveBackdropCapture {
    private static let lock = NSLock()
    private static var inFlight = false

    static func capture(quartzRect: CGRect, blurRadius: CGFloat = 16) async -> (image: NSImage, luminance: Double)? {
        guard AdaptiveGlassSetting.isActive else { return nil }
        guard #available(macOS 14.0, *) else { return nil }

        lock.lock()
        if inFlight {
            lock.unlock()
            return nil
        }
        inFlight = true
        lock.unlock()
        defer {
            lock.lock()
            inFlight = false
            lock.unlock()
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let ownBundleID = Bundle.main.bundleIdentifier
            let ownApps = content.applications.filter { $0.bundleIdentifier == ownBundleID }
            let candidates = content.displays.compactMap { display -> (SCDisplay, CGRect, CGFloat)? in
                let frame = displayFrame(display)
                let overlap = frame.intersection(quartzRect)
                guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { return nil }
                return (display, frame, overlap.width * overlap.height)
            }
            guard let (display, displayRect, _) = candidates.max(by: { $0.2 < $1.2 }) else { return nil }

            let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            let scale = scaleFactor(for: display.displayID)
            let config = SCStreamConfiguration()
            config.width = Int(max(1, (displayRect.width * scale).rounded()))
            config.height = Int(max(1, (displayRect.height * scale).rounded()))
            config.showsCursor = false
            config.scalesToFit = false
            config.captureResolution = .best

            let full = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let scaleX = CGFloat(full.width) / max(displayRect.width, 1)
            let scaleY = CGFloat(full.height) / max(displayRect.height, 1)
            let local = quartzRect.offsetBy(dx: -displayRect.minX, dy: -displayRect.minY)
            let pixelRect = CGRect(
                x: local.minX * scaleX,
                y: local.minY * scaleY,
                width: local.width * scaleX,
                height: local.height * scaleY
            ).integral.intersection(CGRect(x: 0, y: 0, width: full.width, height: full.height))
            guard pixelRect.width >= 1, pixelRect.height >= 1,
                  let cropped = full.cropping(to: pixelRect) else { return nil }

            let blurred = BackdropSampling.blurred(cgImage: cropped, radius: blurRadius * max(scaleX, 1))
                ?? cropped
            let luminance = BackdropSampling.meanLuminance(of: cropped)
            return (NSImage(cgImage: blurred, size: quartzRect.size), luminance)
        } catch {
            NotchDebugLog.shared.log("adaptive capture failed: \(error.localizedDescription)")
            return nil
        }
    }

    @available(macOS 14.0, *)
    private static func displayFrame(_ display: SCDisplay) -> CGRect {
        CGRect(x: display.frame.minX, y: display.frame.minY, width: display.frame.width, height: display.frame.height)
    }

    @available(macOS 14.0, *)
    private static func scaleFactor(for displayID: CGDirectDisplayID) -> CGFloat {
        for screen in NSScreen.screens {
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            if number?.uint32Value == displayID {
                return screen.backingScaleFactor
            }
        }
        return NSScreen.main?.backingScaleFactor ?? 2
    }
}

/// 玻璃底表面的模式
enum AdaptiveBackdropMode: Equatable {
    /// 真实背景：抓自己窗口所在屏幕区域（需要屏幕录制权限，开关打开时才走）
    case realBackdrop
    /// 暂存架：权限开就抓真实背景，否则用桌面壁纸；可选强制深浅
    case shelf(forcedDark: Bool?)
}

/// 玻璃底视图：底图 + 深底烟熏/浅底白纱 + 顶部光泽 + 冷白兜底。
final class AdaptiveGlassSurfaceNSView: NSView {
    struct Config: Equatable {
        var mode: AdaptiveBackdropMode
        var cornerRadius: CGFloat
    }

    var onToneResolved: ((Bool) -> Void)?
    private var config: Config = Config(mode: .realBackdrop, cornerRadius: 16)

    private let baseFill = NSView()
    private let imageView = NSImageView()
    private let tintView = NSView()
    private let glazeView = NSView()
    private let glazeLayer = CAGradientLayer()
    private let floorView = NSView()

    private var gate = BackdropToneGate()
    private var toneDark = false
    private var lastAdaptiveActive = AdaptiveGlassSetting.isActive
    private var currentLuminance: Double = 128
    private var captureTask: Task<Void, Never>?
    private var debounceWork: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true

        baseFill.wantsLayer = true
        addSubview(baseFill)

        imageView.imageScaling = .scaleAxesIndependently
        imageView.imageAlignment = .alignCenter
        addSubview(imageView)

        tintView.wantsLayer = true
        addSubview(tintView)

        glazeView.wantsLayer = true
        glazeLayer.locations = [0, 0.55, 1]
        glazeLayer.startPoint = CGPoint(x: 0.0, y: 1.0)
        glazeLayer.endPoint = CGPoint(x: 1.0, y: 0.0)
        glazeView.layer?.addSublayer(glazeLayer)
        addSubview(glazeView)

        floorView.wantsLayer = true
        addSubview(floorView)

        observeWindow()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) 未实现") }

    /// 纯背景：不参与命中测试，把命中交还给窗口内容视图（宿主）。
    /// 注意不能直接返回 nil：SwiftUI 宿主会因此判定整块区域不可命中，外部拖放就收不到了。
    override func hitTest(_ point: NSPoint) -> NSView? {
        window?.contentView ?? superview
    }

    deinit {
        captureTask?.cancel()
        debounceWork?.cancel()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func configure(_ config: Config) {
        let modeChanged = self.config.mode != config.mode
        let activeChanged = lastAdaptiveActive != AdaptiveGlassSetting.isActive
        lastAdaptiveActive = AdaptiveGlassSetting.isActive
        self.config = config
        layer?.cornerRadius = config.cornerRadius
        if modeChanged || activeChanged {
            gate = BackdropToneGate()
            refresh()
        }
    }

    /// 外部触发重新判定（比如窗口刚显示、设置切换）
    func refresh() {
        debounceWork?.cancel()
        debounceWork = nil
        captureTask?.cancel()

        if case .shelf(let forcedDark) = config.mode, let forcedDark {
            applyTone(forcedDark, luminance: forcedDark ? 0 : 255)
            captureBackdrop(applyToneByLuminance: false, fixedTone: forcedDark)
            return
        }

        let useReal = AdaptiveGlassSetting.isActive
        if useReal {
            applySystemFallback()
            captureBackdrop(applyToneByLuminance: true, fixedTone: nil)
        } else if case .shelf = config.mode {
            applyWallpaperFallback()
        } else {
            // 真实背景模式但开关没开/没权限：退回按系统外观的半透明底
            applySystemFallback()
        }
    }

    /// 方案 A：按桌面壁纸判断；取不到就退回系统外观
    private func applyWallpaperFallback() {
        if let window, let result = BackdropSampling.wallpaperBackdrop(
            for: window,
            quartzRect: BackdropSampling.quartzRect(for: window)
        ) {
            currentLuminance = result.luminance
            let dark = gate.resolve(luminance: result.luminance)
            imageView.image = result.image
            imageView.isHidden = false
            applyTone(dark, luminance: result.luminance)
        } else {
            applySystemFallback()
        }
    }

    private func applySystemFallback() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        imageView.image = nil
        imageView.isHidden = true
        applyTone(dark, luminance: dark ? 0 : 255)
    }

    private func captureBackdrop(applyToneByLuminance: Bool, fixedTone: Bool?) {
        guard let window else { return }
        let rect = BackdropSampling.quartzRect(for: window)
        let mode = config.mode
        captureTask = Task { [weak self] in
            let result: (image: NSImage, luminance: Double)?
            if AdaptiveGlassSetting.isActive {
                result = await AdaptiveBackdropCapture.capture(quartzRect: rect)
            } else if case .shelf = mode {
                result = nil
            } else {
                result = nil
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.config.mode != mode { return }
                if let result {
                    self.imageView.image = result.image
                    self.imageView.isHidden = false
                    self.currentLuminance = result.luminance
                    if applyToneByLuminance {
                        let dark = self.gate.resolve(luminance: result.luminance)
                        self.applyTone(dark, luminance: result.luminance)
                    } else if let fixedTone {
                        self.applyTone(fixedTone, luminance: result.luminance)
                    }
                } else if let fixedTone {
                    self.applyTone(fixedTone, luminance: fixedTone ? 0 : 255)
                } else if case .shelf = mode {
                    self.applyWallpaperFallback()
                } else {
                    self.applySystemFallback()
                }
            }
        }
    }

    private func applyTone(_ dark: Bool, luminance: Double) {
        let changed = toneDark != dark
        toneDark = dark
        currentLuminance = luminance

        baseFill.layer?.backgroundColor = (dark
            ? NSColor.black.withAlphaComponent(0.46)
            : NSColor.white.withAlphaComponent(0.62)).cgColor

        if dark {
            tintView.layer?.backgroundColor = BackdropTone.smoke.withAlphaComponent(BackdropTone.smokeAlpha).cgColor
            tintView.isHidden = false
            glazeLayer.colors = [
                NSColor.white.withAlphaComponent(BackdropTone.darkSheenTop).cgColor,
                NSColor.white.withAlphaComponent(BackdropTone.darkSheenTop * 0.5).cgColor,
                NSColor.white.withAlphaComponent(BackdropTone.darkSheenBottom).cgColor
            ]
            floorView.isHidden = true
        } else {
            tintView.isHidden = true
            let sheenEnd = NSColor(srgbRed: 242 / 255, green: 245 / 255, blue: 250 / 255, alpha: 1)
            glazeLayer.colors = [
                NSColor.white.withAlphaComponent(BackdropTone.lightSheenTop).cgColor,
                NSColor.white.withAlphaComponent(BackdropTone.lightSheenTop * 0.45).cgColor,
                sheenEnd.withAlphaComponent(BackdropTone.lightSheenBottom).cgColor
            ]
            let floor = BackdropTone.veilAlpha(for: luminance)
            floorView.isHidden = floor <= 0
            floorView.layer?.backgroundColor = BackdropTone.veilColor.withAlphaComponent(floor).cgColor
        }

        // 减弱透明：保留底图，只压一层约 30% 的实底纱
        let veil = AppearanceRuntime.veilAlpha
        if veil > 0 {
            let veilColor = dark ? NSColor.black : NSColor.white
            floorView.isHidden = false
            floorView.layer?.backgroundColor = veilColor.withAlphaComponent(veil).cgColor
        }

        if changed {
            let callback = onToneResolved
            DispatchQueue.main.async {
                callback?(dark)
            }
        }
    }

    override func layout() {
        super.layout()
        baseFill.frame = bounds
        imageView.frame = bounds
        tintView.frame = bounds
        glazeView.frame = bounds
        floorView.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glazeLayer.frame = glazeView.bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observeWindow()
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // 没有真实底图时按系统外观兜底
        if imageView.isHidden { refresh() }
    }

    // MARK: - 窗口位置/大小变化后重抓（去抖 0.15s）

    private func observeWindow() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        guard let window else { return }
        let names: [Notification.Name] = [
            NSWindow.didResizeNotification,
            NSWindow.didMoveNotification,
            NSWindow.didChangeScreenNotification,
            NSWindow.didBecomeKeyNotification
        ]
        for name in names {
            let token = NotificationCenter.default.addObserver(
                forName: name,
                object: window,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleDebouncedRefresh()
            }
            observers.append(token)
        }
        let screenToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleDebouncedRefresh()
        }
        observers.append(screenToken)
    }

    private func scheduleDebouncedRefresh() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refresh()
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
}

/// SwiftUI 包装：玻璃底表面。
struct AdaptiveGlassSurface: NSViewRepresentable {
    var mode: AdaptiveBackdropMode
    var cornerRadius: CGFloat
    var onTone: (Bool) -> Void

    func makeNSView(context: Context) -> AdaptiveGlassSurfaceNSView {
        let view = AdaptiveGlassSurfaceNSView()
        view.onToneResolved = onTone
        view.configure(.init(mode: mode, cornerRadius: cornerRadius))
        return view
    }

    func updateNSView(_ nsView: AdaptiveGlassSurfaceNSView, context: Context) {
        nsView.onToneResolved = onTone
        nsView.configure(.init(mode: mode, cornerRadius: cornerRadius))
    }
}

/// 轻量 Ink 配色：深底白字、浅底深墨字
enum AdaptiveInk {
    static func primary(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.92) : Color(nsColor: BackdropTone.inkDark)
    }
    static func secondary(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.72) : Color(nsColor: BackdropTone.inkDarkSoft)
    }
    static func faint(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.5) : Color(nsColor: BackdropTone.inkDarkFaint)
    }
    static func symbol(_ dark: Bool) -> NSColor {
        dark ? NSColor.white.withAlphaComponent(0.85) : BackdropTone.inkDark
    }
}