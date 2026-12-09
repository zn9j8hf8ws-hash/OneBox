import Foundation
import SQLite3

enum TieZImportService {
    static func importHistory(into database: ClipDatabase, imageStore: ImageStore) throws -> Int {
        let oldURL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.tiez/clipboard.db")
        guard FileManager.default.fileExists(atPath: oldURL.path) else { return 0 }

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(oldURL.path, &db, flags, nil) == SQLITE_OK else {
            throw ClipDatabaseError.open("无法打开 TieZ 数据库")
        }
        defer { sqlite3_close(db) }

        let sql = """
        SELECT id, content_type, content, source_app, timestamp, is_pinned, use_count
        FROM clipboard_history ORDER BY timestamp ASC
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw ClipDatabaseError.sql("无法读取 TieZ 历史")
        }
        defer { sqlite3_finalize(stmt) }

        var imported = 0
        while sqlite3_step(stmt) == SQLITE_ROW {
            let oldID = sqlite3_column_int64(stmt, 0)
            let type = text(stmt, 1)
            let content = text(stmt, 2)
            let source = text(stmt, 3)
            let stamp = sqlite3_column_int64(stmt, 4)
            let pinned = sqlite3_column_int(stmt, 5) != 0
            let useCount = Int(sqlite3_column_int64(stmt, 6))
            let date = Date(timeIntervalSince1970: stamp > 10_000_000_000 ? Double(stamp) / 1000 : Double(stamp))

            var kind = ClipKind.text
            var imagePath: String?
            var filePaths: [String] = []

            switch type {
            case "image":
                kind = .image
                if FileManager.default.fileExists(atPath: content),
                   let data = try? Data(contentsOf: URL(fileURLWithPath: content)),
                   let path = imageStore.saveImage(data: data, hash: "tiez-\(oldID)") {
                    imagePath = path
                } else {
                    continue
                }
            case "file":
                kind = .file
                filePaths = content.split(whereSeparator: \.isNewline).map(String.init)
            case "rich_text":
                kind = .richText
            case "url":
                kind = .url
            default:
                kind = .text
            }

            let item = ClipItem(
                id: 0,
                kind: kind,
                text: kind == .image ? "" : content,
                imagePath: imagePath,
                rtfPath: nil,
                filePaths: filePaths,
                sourceApp: source,
                createdAt: date,
                isPinned: pinned,
                hash: "tiez-import-\(oldID)",
                useCount: useCount
            )
            _ = try database.upsert(item, deduplicate: true)
            imported += 1
        }
        return imported
    }

    private static func text(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let pointer = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: pointer)
    }
}
