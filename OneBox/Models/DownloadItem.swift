import Foundation

struct DownloadItem: Identifiable, Equatable {
    var id: Int64
    var filePath: String
    var fileName: String
    var fileSize: Int64
    var createdAt: Date
    var modifiedAt: Date
    var isPinned: Bool

    var fileExists: Bool {
        FileManager.default.fileExists(atPath: filePath)
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var secondaryText: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        let time = formatter.localizedString(for: modifiedAt, relativeTo: Date())
        return fileExists ? "\(sizeText) · \(time)" : "源文件已丢失 · \(time)"
    }

    var timeText: String {
        DateFormatter.localizedString(from: modifiedAt, dateStyle: .none, timeStyle: .short)
    }
}

struct DownloadHourGroup: Identifiable {
    let id: String
    let title: String
    let items: [DownloadItem]
}
