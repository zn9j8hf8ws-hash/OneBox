import AppKit
import CryptoKit
import Foundation

final class ClipboardMonitor {
    var onCapture: ((ClipItem) -> Void)?

    private let imageStore: ImageStore
    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var suppressNextChange = false
    private var lastHash: String?
    private var lastCaptureDate = Date.distantPast

    init(imageStore: ImageStore) {
        self.imageStore = imageStore
    }

    var isRunning: Bool { timer != nil }

    func start() {
        stop()
        lastChangeCount = NSPasteboard.general.changeCount
        let timer = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.poll()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func suppressNextPasteboardChange() {
        suppressNextChange = true
    }

    private func poll() {
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return }

        if suppressNextChange {
            suppressNextChange = false
            lastChangeCount = changeCount
            return
        }

        guard let app = NSWorkspace.shared.frontmostApplication else {
            return
        }
        guard app.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return
        }

        lastChangeCount = changeCount

        guard let item = capture(
            from: pasteboard,
            sourceApp: app.localizedName ?? "未知应用",
            sourceBundleID: app.bundleIdentifier
        ) else {
            return
        }
        let now = Date()
        if item.hash == lastHash && now.timeIntervalSince(lastCaptureDate) < 0.8 {
            return
        }
        lastHash = item.hash
        lastCaptureDate = now
        onCapture?(item)
    }

    private func capture(
        from pasteboard: NSPasteboard,
        sourceApp: String,
        sourceBundleID: String?
    ) -> ClipItem? {
        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL],
           !urls.isEmpty {
            let paths = urls.map(\.path)
            let hash = Self.sha256String("file\n" + paths.joined(separator: "\n"))
            return makeItem(
                kind: .file,
                text: paths.joined(separator: "\n"),
                filePaths: paths,
                sourceApp: sourceApp,
                sourceBundleID: sourceBundleID,
                hash: hash
            )
        }

        if let imageData = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff),
           let hash = Self.imageHash(imageData),
           let path = imageStore.saveImage(data: imageData, hash: hash) {
            return makeItem(
                kind: .image,
                text: "",
                imagePath: path,
                sourceApp: sourceApp,
                sourceBundleID: sourceBundleID,
                hash: hash
            )
        }

        if let rtf = pasteboard.data(forType: .rtf),
           let text = pasteboard.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let hash = "rtf-" + Self.sha256Data(rtf)
            let path = imageStore.saveRTF(data: rtf, hash: hash)
            return makeItem(
                kind: .richText,
                text: text,
                rtfPath: path,
                sourceApp: sourceApp,
                sourceBundleID: sourceBundleID,
                hash: hash
            )
        }

        if let raw = pasteboard.string(forType: .string) {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let kind = Self.isURL(text) ? ClipKind.url : .text
            let hash = Self.sha256String("\(kind.rawValue)\n\(text)")
            let stored = Self.externalizedText(text, hash: hash, imageStore: imageStore)
            return makeItem(
                kind: kind,
                text: stored.text,
                textPath: stored.path,
                sourceApp: sourceApp,
                sourceBundleID: sourceBundleID,
                hash: hash
            )
        }

        return nil
    }

    private func makeItem(
        kind: ClipKind,
        text: String,
        imagePath: String? = nil,
        rtfPath: String? = nil,
        textPath: String? = nil,
        filePaths: [String] = [],
        sourceApp: String,
        sourceBundleID: String?,
        hash: String
    ) -> ClipItem {
        ClipItem(
            id: 0,
            kind: kind,
            text: text,
            imagePath: imagePath,
            rtfPath: rtfPath,
            textPath: textPath,
            filePaths: filePaths,
            sourceApp: sourceApp,
            sourceBundleID: sourceBundleID,
            createdAt: Date(),
            isPinned: false,
            hash: hash,
            useCount: 0
        )
    }

    private static func isURL(_ text: String) -> Bool {
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "ftp", "file"].contains(scheme) else {
            return false
        }
        return url.host != nil || scheme == "file"
    }

    private static func externalizedText(
        _ text: String,
        hash: String,
        imageStore: ImageStore
    ) -> (text: String, path: String?) {
        let limit = 64_000
        guard text.utf8.count > limit else { return (text, nil) }
        let path = imageStore.savePlainText(text, hash: hash)
        let preview = String(text.prefix(8_000)) + "\n…"
        return (preview, path)
    }

    private static func sha256String(_ value: String) -> String {
        sha256Data(Data(value.utf8))
    }

    private static func sha256Data(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func imageHash(_ data: Data) -> String? {
        guard let image = NSImage(data: data) else { return nil }
        var rect = NSRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return sha256Data(Data(pixels))
    }
}
