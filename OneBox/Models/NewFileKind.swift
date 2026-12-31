import Foundation

/// 右键「新建」支持的四类文件。主程序与 Finder 扩展共用这一份定义。
enum NewFileKind: String, CaseIterable {
    case spreadsheet = "xlsx"
    case document = "docx"
    case text = "txt"
    case markdown = "md"

    var baseName: String {
        switch self {
        case .spreadsheet: return "新建表格"
        case .document: return "新建文档"
        case .text: return "新建文本"
        case .markdown: return "新建Markdown"
        }
    }

    var menuTitle: String { "\(baseName).\(rawValue)" }
}
