import AppKit
import Foundation

/// 判断 Finder 扩展当前是否启用。macOS 没有直接查询的 API，
/// 只能问 pluginkit：启用状态在输出里以 "+" 开头。
enum FinderExtensionStatus {
    case enabled
    case disabled
    case missing

    static let bundleID = "com.liu.onebox.FinderSyncExt"

    static func current() -> FinderExtensionStatus {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = ["-m", "-i", bundleID]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return .missing
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let output = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !output.isEmpty else {
            return .missing
        }
        return output.hasPrefix("+") ? .enabled : .disabled
    }

    /// 跳到「系统设置 → 登录项与扩展」，新系统里访达扩展在这里。
    static func openExtensionSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.ExtensionsPreferences",
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}
