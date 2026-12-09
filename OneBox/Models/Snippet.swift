import Foundation

struct Snippet: Identifiable, Equatable {
    var id: Int64
    var title: String
    var content: String
    var createdAt: Date
    var groupName: String = ""

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let firstLine = content
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        return firstLine ?? "未命名常用语"
    }
}
