import Foundation

enum ClipKind: String, CaseIterable, Codable, Identifiable {
    case text
    case richText = "rich_text"
    case image
    case file
    case url

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: return "文本"
        case .richText: return "富文本"
        case .image: return "图片"
        case .file: return "文件"
        case .url: return "链接"
        }
    }

    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .richText: return "doc.richtext"
        case .image: return "photo"
        case .file: return "doc"
        case .url: return "link"
        }
    }
}

struct ClipItem: Identifiable, Equatable {
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        return formatter
    }()

    var id: Int64
    var kind: ClipKind
    var text: String
    var imagePath: String?
    var rtfPath: String?
    var textPath: String? = nil
    var filePaths: [String]
    var sourceApp: String
    var sourceBundleID: String? = nil
    var createdAt: Date
    var isPinned: Bool
    var hash: String
    var useCount: Int

    var preview: String {
        switch kind {
        case .image:
            return "图片"
        case .file:
            return filePaths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "、")
        case .text, .richText, .url:
            let line = text
                .split(whereSeparator: \.isNewline)
                .map(String.init)
                .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
                ?? text
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count <= 240 { return trimmed }
            return String(trimmed.prefix(240)) + "…"
        }
    }

    var secondaryText: String {
        "\(displaySourceApp) · \(relativeTimeText)"
    }

    var displaySourceApp: String {
        sourceApp.isEmpty ? "OneBox" : sourceApp
    }

    var relativeTimeText: String {
        Self.relativeFormatter.localizedString(for: createdAt, relativeTo: Date())
    }
}

struct CapsulePayload {
    let kind: ClipKind
    let sourceApp: String
    let preview: String
}

enum LibraryMode: String, CaseIterable, Identifiable {
    case clipboard
    case downloads

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clipboard: return "复制"
        case .downloads: return "下载"
        }
    }
}

/// 复制列表顶部的类型筛选：不做标签体系，只按内容形式看。
/// 文字包含富文本；文件类型只在“全部”里出现。
enum ClipFilter: String, CaseIterable, Identifiable {
    case all
    case text
    case image
    case link

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .text: return "文字"
        case .image: return "图片"
        case .link: return "链接"
        }
    }

    var kinds: [ClipKind]? {
        switch self {
        case .all: return nil
        case .text: return [.text, .richText]
        case .image: return [.image]
        case .link: return [.url]
        }
    }
}
