import Foundation

/// 刘海暂存架的调试日志。默认关闭，设置里可开启与导出。
/// 只记录事件类型、坐标、数据类型名和数量，不记录正文、图片内容、完整路径。
final class NotchDebugLog {
    static let shared = NotchDebugLog()

    private let queue = DispatchQueue(label: "com.liu.onebox.notchShelf.log", qos: .utility)
    private let maxBytes = 2 * 1024 * 1024

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: "notchShelfDebugLog")
    }

    func log(_ message: @autoclosure () -> String) {
        guard isEnabled else { return }
        let line = message()
        queue.async { [weak self] in
            self?.append(line)
        }
    }

    /// 导出当前日志到指定位置，返回是否成功。
    func export(to url: URL) -> Bool {
        queue.sync {
            guard FileManager.default.fileExists(atPath: AppPaths.notchShelfLogURL.path) else { return false }
            do {
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
                try FileManager.default.copyItem(at: AppPaths.notchShelfLogURL, to: url)
                return true
            } catch {
                return false
            }
        }
    }

    func clear() {
        queue.async {
            try? FileManager.default.removeItem(at: AppPaths.notchShelfLogURL)
        }
    }

    private func append(_ message: String) {
        let stamp = Self.timestamp()
        let line = "[\(stamp)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        let url = AppPaths.notchShelfLogURL
        let manager = FileManager.default

        // 超过上限就轮换，避免日志无限变大
        if let size = (try? manager.attributesOfItem(atPath: url.path))?[.size] as? Int, size > maxBytes {
            let old = url.deletingLastPathComponent().appendingPathComponent("debug.old.log")
            try? manager.removeItem(at: old)
            try? manager.moveItem(at: url, to: old)
        }

        if !manager.fileExists(atPath: url.path) {
            manager.createFile(atPath: url.path, contents: data)
        } else if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }
}