import Foundation

enum AppPaths {
    static let supportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("OneBox", isDirectory: true)
    }()

    static let imagesDirectory = supportDirectory.appendingPathComponent("images", isDirectory: true)
    static let richTextDirectory = supportDirectory.appendingPathComponent("richtext", isDirectory: true)
    static let databaseURL = supportDirectory.appendingPathComponent("onebox.sqlite")
    static var defaultDownloadFolderPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads/日常下载", isDirectory: true)
            .path
    }

    static func ensureDirectories() {
        let manager = FileManager.default
        try? manager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try? manager.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try? manager.createDirectory(at: richTextDirectory, withIntermediateDirectories: true)
    }
}
