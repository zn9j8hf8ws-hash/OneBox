import Foundation
import CryptoKit
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum ClipDatabaseError: LocalizedError {
    case open(String)
    case sql(String)

    var errorDescription: String? {
        switch self {
        case .open(let message): return "无法打开数据库：\(message)"
        case .sql(let message): return "数据库操作失败：\(message)"
        }
    }
}

final class ClipDatabase {
    private var db: OpaquePointer?
    private let lock = NSLock()

    init() throws {
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(AppPaths.databaseURL.path, &db, flags, nil) != SQLITE_OK {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            throw ClipDatabaseError.open(message)
        }
        sqlite3_busy_timeout(db, 2_000)
        try execute("PRAGMA journal_mode=WAL;")
        try execute("PRAGMA synchronous=NORMAL;")
        try createSchema()
    }

    deinit {
        close()
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    func fetch(search: String, kinds: [ClipKind]?, limit: Int = 500) throws -> [ClipItem] {
        lock.lock()
        defer { lock.unlock() }
        return try fetchUnlocked(search: search, kinds: kinds, limit: limit)
    }

    @discardableResult
    func upsert(_ item: ClipItem, deduplicate: Bool = true) throws -> ClipItem {
        lock.lock()
        defer { lock.unlock() }

        let pathsJSON = try encodePaths(item.filePaths)
        if deduplicate, let existingID = try idForHashUnlocked(item.hash) {
            let sql = """
            UPDATE clips SET kind = ?, text = ?, image_path = ?, rtf_path = ?, file_paths = ?,
                source_app = ?, source_bundle_id = ?, created_at = ?, use_count = use_count + 1, text_path = ?
            WHERE id = ?
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, item.kind.rawValue)
            bindText(stmt, 2, item.text)
            bindOptionalText(stmt, 3, item.imagePath)
            bindOptionalText(stmt, 4, item.rtfPath)
            bindText(stmt, 5, pathsJSON)
            bindText(stmt, 6, item.sourceApp)
            bindOptionalText(stmt, 7, item.sourceBundleID)
            sqlite3_bind_double(stmt, 8, item.createdAt.timeIntervalSince1970)
            bindOptionalText(stmt, 9, item.textPath)
            sqlite3_bind_int64(stmt, 10, existingID)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
            return try itemUnlocked(id: existingID) ?? item
        }

        let sql = """
        INSERT INTO clips (kind, text, image_path, rtf_path, file_paths, source_app, source_bundle_id, created_at, pinned, hash, use_count, text_path)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?)
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, item.kind.rawValue)
        bindText(stmt, 2, item.text)
        bindOptionalText(stmt, 3, item.imagePath)
        bindOptionalText(stmt, 4, item.rtfPath)
        bindText(stmt, 5, pathsJSON)
        bindText(stmt, 6, item.sourceApp)
        bindOptionalText(stmt, 7, item.sourceBundleID)
        sqlite3_bind_double(stmt, 8, item.createdAt.timeIntervalSince1970)
        sqlite3_bind_int(stmt, 9, item.isPinned ? 1 : 0)
        bindText(stmt, 10, item.hash)
        bindOptionalText(stmt, 11, item.textPath)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
        let newID = sqlite3_last_insert_rowid(db)
        return try itemUnlocked(id: newID) ?? item
    }

    func setPinned(id: Int64, pinned: Bool) throws {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("UPDATE clips SET pinned = ? WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, pinned ? 1 : 0)
        sqlite3_bind_int64(stmt, 2, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    func touch(id: Int64, at date: Date = Date()) throws {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("UPDATE clips SET created_at = ?, use_count = use_count + 1 WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, date.timeIntervalSince1970)
        sqlite3_bind_int64(stmt, 2, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    func updateText(id: Int64, text: String, kind: ClipKind) throws {
        lock.lock()
        defer { lock.unlock() }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hash = SHA256.hash(data: Data("\(kind.rawValue)\n\(trimmed)".utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        let stmt = try prepare("UPDATE clips SET text = ?, hash = ?, created_at = ?, text_path = NULL WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, trimmed)
        bindText(stmt, 2, hash)
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        sqlite3_bind_int64(stmt, 4, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    func delete(id: Int64) throws -> ClipItem? {
        lock.lock()
        defer { lock.unlock() }
        guard let item = try itemUnlocked(id: id) else { return nil }
        let stmt = try prepare("DELETE FROM clips WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
        return item
    }

    func delete(ids: Set<Int64>) throws -> [ClipItem] {
        guard !ids.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }

        var removed: [ClipItem] = []
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            for id in ids {
                guard let item = try itemUnlocked(id: id) else { continue }
                let stmt = try prepare("DELETE FROM clips WHERE id = ?")
                sqlite3_bind_int64(stmt, 1, id)
                guard sqlite3_step(stmt) == SQLITE_DONE else {
                    sqlite3_finalize(stmt)
                    throw lastError()
                }
                sqlite3_finalize(stmt)
                removed.append(item)
            }
            try execute("COMMIT;")
            return removed
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func clearAll() throws -> [ClipItem] {
        lock.lock()
        defer { lock.unlock() }
        let items = try fetchUnlocked(search: "", kinds: nil, limit: 100_000)
        try execute("DELETE FROM clips;")
        return items
    }

    func purgeExpired(before cutoff: Date) throws -> [ClipItem] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
        SELECT id, kind, text, image_path, rtf_path, file_paths, source_app, source_bundle_id, created_at, pinned, hash, use_count, text_path
        FROM clips WHERE pinned = 0 AND created_at < ? ORDER BY created_at ASC
        """
        let stmt = try prepare(sql)
        sqlite3_bind_double(stmt, 1, cutoff.timeIntervalSince1970)
        var items: [ClipItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            items.append(rowItem(stmt))
        }
        sqlite3_finalize(stmt)

        let deleteStmt = try prepare("DELETE FROM clips WHERE pinned = 0 AND created_at < ?")
        defer { sqlite3_finalize(deleteStmt) }
        sqlite3_bind_double(deleteStmt, 1, cutoff.timeIntervalSince1970)
        guard sqlite3_step(deleteStmt) == SQLITE_DONE else { throw lastError() }
        return items
    }

    func count() throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("SELECT COUNT(*) FROM clips")
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { throw lastError() }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    @discardableResult
    func upsertDownload(fileURL: URL) throws -> DownloadItem {
        lock.lock()
        defer { lock.unlock() }
        let values = try fileURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = Int64(values.fileSize ?? 0)
        let modified = values.contentModificationDate ?? Date()
        let now = Date()
        let sql = """
        INSERT INTO downloads (file_path, file_name, file_size, created_at, modified_at, pinned)
        VALUES (?, ?, ?, ?, ?, 0)
        ON CONFLICT(file_path) DO UPDATE SET
            file_name = excluded.file_name,
            file_size = excluded.file_size,
            created_at = excluded.created_at,
            modified_at = excluded.modified_at
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, fileURL.path)
        bindText(stmt, 2, fileURL.lastPathComponent)
        sqlite3_bind_int64(stmt, 3, size)
        sqlite3_bind_double(stmt, 4, now.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 5, modified.timeIntervalSince1970)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }

        let query = try prepare("SELECT id, file_path, file_name, file_size, created_at, modified_at, pinned FROM downloads WHERE file_path = ?")
        defer { sqlite3_finalize(query) }
        bindText(query, 1, fileURL.path)
        guard sqlite3_step(query) == SQLITE_ROW else { throw lastError() }
        return downloadRow(query)
    }

    func fetchDownloads(search: String, limit: Int = 500) throws -> [DownloadItem] {
        lock.lock()
        defer { lock.unlock() }
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var sql = "SELECT id, file_path, file_name, file_size, created_at, modified_at, pinned FROM downloads"
        if !trimmed.isEmpty {
            sql += " WHERE file_name LIKE ? ESCAPE '\\' OR file_path LIKE ? ESCAPE '\\'"
        }
        sql += " ORDER BY pinned DESC, modified_at DESC LIMIT ?"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var index: Int32 = 1
        if !trimmed.isEmpty {
            let escaped = trimmed
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_")
            let pattern = "%\(escaped)%"
            bindText(stmt, index, pattern)
            bindText(stmt, index + 1, pattern)
            index += 2
        }
        sqlite3_bind_int(stmt, index, Int32(limit))
        var items: [DownloadItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            items.append(downloadRow(stmt))
        }
        return items
    }

    func deleteDownload(id: Int64) throws {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("DELETE FROM downloads WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    func deleteDownloads(ids: Set<Int64>) throws {
        guard !ids.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }

        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            for id in ids {
                let stmt = try prepare("DELETE FROM downloads WHERE id = ?")
                sqlite3_bind_int64(stmt, 1, id)
                guard sqlite3_step(stmt) == SQLITE_DONE else {
                    sqlite3_finalize(stmt)
                    throw lastError()
                }
                sqlite3_finalize(stmt)
            }
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func setDownloadPinned(id: Int64, pinned: Bool) throws {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("UPDATE downloads SET pinned = ? WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, pinned ? 1 : 0)
        sqlite3_bind_int64(stmt, 2, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    func clearDownloads() throws {
        lock.lock()
        defer { lock.unlock() }
        try execute("DELETE FROM downloads;")
    }

    func downloadCount() throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("SELECT COUNT(*) FROM downloads")
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { throw lastError() }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    func purgeExpiredDownloads(before cutoff: Date) throws -> [DownloadItem] {
        lock.lock()
        defer { lock.unlock() }
        let query = try prepare("SELECT id, file_path, file_name, file_size, created_at, modified_at, pinned FROM downloads WHERE pinned = 0 AND created_at < ?")
        defer { sqlite3_finalize(query) }
        sqlite3_bind_double(query, 1, cutoff.timeIntervalSince1970)
        var items: [DownloadItem] = []
        while sqlite3_step(query) == SQLITE_ROW {
            items.append(downloadRow(query))
        }
        let deleteStmt = try prepare("DELETE FROM downloads WHERE pinned = 0 AND created_at < ?")
        defer { sqlite3_finalize(deleteStmt) }
        sqlite3_bind_double(deleteStmt, 1, cutoff.timeIntervalSince1970)
        guard sqlite3_step(deleteStmt) == SQLITE_DONE else { throw lastError() }
        return items
    }

    func item(id: Int64) throws -> ClipItem? {
        lock.lock()
        defer { lock.unlock() }
        return try itemUnlocked(id: id)
    }

    func allAssetPaths() throws -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("SELECT image_path, rtf_path, text_path FROM clips WHERE image_path IS NOT NULL OR rtf_path IS NOT NULL OR text_path IS NOT NULL")
        defer { sqlite3_finalize(stmt) }
        var paths = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let imagePath = optionalString(stmt, 0) { paths.insert(imagePath) }
            if let rtfPath = optionalString(stmt, 1) { paths.insert(rtfPath) }
            if let textPath = optionalString(stmt, 2) { paths.insert(textPath) }
        }
        return paths
    }

    func fetchSnippets() throws -> [Snippet] {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("SELECT id, title, content, created_at, group_name FROM snippets ORDER BY sort_index ASC, created_at DESC")
        defer { sqlite3_finalize(stmt) }
        var snippets: [Snippet] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            snippets.append(Snippet(
                id: sqlite3_column_int64(stmt, 0),
                title: string(stmt, 1),
                content: string(stmt, 2),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3)),
                groupName: string(stmt, 4)
            ))
        }
        return snippets
    }

    @discardableResult
    func addSnippet(title: String, content: String, group: String = "") throws -> Snippet {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("INSERT INTO snippets (title, content, created_at, group_name) VALUES (?, ?, ?, ?)")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, title)
        bindText(stmt, 2, content)
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        bindText(stmt, 4, group)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
        return Snippet(id: sqlite3_last_insert_rowid(db), title: title, content: content, createdAt: Date(), groupName: group)
    }

    func updateSnippet(id: Int64, title: String, content: String, group: String = "") throws {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("UPDATE snippets SET title = ?, content = ?, group_name = ? WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, title)
        bindText(stmt, 2, content)
        bindText(stmt, 3, group)
        sqlite3_bind_int64(stmt, 4, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    func updateSnippetOrder(_ orderedIDs: [Int64]) throws {
        lock.lock()
        defer { lock.unlock() }
        try execute("BEGIN;")
        do {
            let stmt = try prepare("UPDATE snippets SET sort_index = ? WHERE id = ?")
            defer { sqlite3_finalize(stmt) }
            for (index, id) in orderedIDs.enumerated() {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                sqlite3_bind_int64(stmt, 1, Int64(index))
                sqlite3_bind_int64(stmt, 2, id)
                guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
            }
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func moveSnippet(id: Int64, toGroup group: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("UPDATE snippets SET group_name = ? WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, group)
        sqlite3_bind_int64(stmt, 2, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    func deleteSnippet(id: Int64) throws {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("DELETE FROM snippets WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError() }
    }

    private func createSchema() throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS clips (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            text TEXT NOT NULL DEFAULT '',
            image_path TEXT,
            rtf_path TEXT,
            file_paths TEXT NOT NULL DEFAULT '[]',
            source_app TEXT NOT NULL DEFAULT '',
            source_bundle_id TEXT,
            created_at REAL NOT NULL,
            pinned INTEGER NOT NULL DEFAULT 0,
            hash TEXT NOT NULL,
            use_count INTEGER NOT NULL DEFAULT 0,
            text_path TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_clips_hash ON clips(hash);
        CREATE INDEX IF NOT EXISTS idx_clips_created_at ON clips(created_at DESC);
        CREATE INDEX IF NOT EXISTS idx_clips_pinned_created ON clips(pinned DESC, created_at DESC);
        CREATE TABLE IF NOT EXISTS snippets (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL DEFAULT '',
            content TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS downloads (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            file_path TEXT NOT NULL UNIQUE,
            file_name TEXT NOT NULL,
            file_size INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL,
            modified_at REAL NOT NULL,
            pinned INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS idx_downloads_created_at ON downloads(created_at DESC);
        """)
        try? execute("ALTER TABLE downloads ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0;")
        try? execute("ALTER TABLE clips ADD COLUMN text_path TEXT;")
        try? execute("ALTER TABLE clips ADD COLUMN source_bundle_id TEXT;")
        try? execute("ALTER TABLE snippets ADD COLUMN group_name TEXT NOT NULL DEFAULT '';")
        try? execute("ALTER TABLE snippets ADD COLUMN sort_index INTEGER NOT NULL DEFAULT 0;")
    }

    private func fetchUnlocked(search: String, kinds: [ClipKind]?, limit: Int) throws -> [ClipItem] {
        var clauses: [String] = []
        if let kinds, !kinds.isEmpty {
            let placeholders = Array(repeating: "?", count: kinds.count).joined(separator: ",")
            clauses.append("kind IN (\(placeholders))")
        }
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            clauses.append("(text LIKE ? ESCAPE '\\' OR source_app LIKE ? ESCAPE '\\' OR file_paths LIKE ? ESCAPE '\\')")
        }

        var sql = """
        SELECT id, kind, text, image_path, rtf_path, file_paths, source_app, source_bundle_id, created_at, pinned, hash, use_count, text_path
        FROM clips
        """
        if !clauses.isEmpty { sql += " WHERE " + clauses.joined(separator: " AND ") }
        sql += " ORDER BY pinned DESC, created_at DESC LIMIT ?"

        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var index: Int32 = 1
        if let kinds, !kinds.isEmpty {
            for kind in kinds {
                bindText(stmt, index, kind.rawValue)
                index += 1
            }
        }
        if !trimmed.isEmpty {
            let escaped = trimmed
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_")
            let pattern = "%\(escaped)%"
            for _ in 0..<3 {
                bindText(stmt, index, pattern)
                index += 1
            }
        }
        sqlite3_bind_int(stmt, index, Int32(limit))

        var items: [ClipItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            items.append(rowItem(stmt))
        }
        return items
    }

    private func idForHashUnlocked(_ hash: String) throws -> Int64? {
        let stmt = try prepare("SELECT id FROM clips WHERE hash = ? ORDER BY created_at DESC LIMIT 1")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, hash)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return sqlite3_column_int64(stmt, 0)
    }

    private func itemUnlocked(id: Int64) throws -> ClipItem? {
        let stmt = try prepare("""
        SELECT id, kind, text, image_path, rtf_path, file_paths, source_app, source_bundle_id, created_at, pinned, hash, use_count, text_path
        FROM clips WHERE id = ?
        """)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return rowItem(stmt)
    }

    private func rowItem(_ stmt: OpaquePointer?) -> ClipItem {
        let kindRaw = string(stmt, 1)
        let pathsJSON = string(stmt, 5)
        let paths = (try? JSONDecoder().decode([String].self, from: Data(pathsJSON.utf8))) ?? []
        let textPath = optionalString(stmt, 12)
        let storedText = string(stmt, 2)
        let text = textPath != nil && storedText.count > 16_384
            ? String(storedText.prefix(16_384))
            : storedText
        return ClipItem(
            id: sqlite3_column_int64(stmt, 0),
            kind: ClipKind(rawValue: kindRaw) ?? .text,
            text: text,
            imagePath: optionalString(stmt, 3),
            rtfPath: optionalString(stmt, 4),
            textPath: textPath,
            filePaths: paths,
            sourceApp: string(stmt, 6),
            sourceBundleID: optionalString(stmt, 7),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8)),
            isPinned: sqlite3_column_int(stmt, 9) != 0,
            hash: string(stmt, 10),
            useCount: Int(sqlite3_column_int64(stmt, 11))
        )
    }

    private func downloadRow(_ stmt: OpaquePointer?) -> DownloadItem {
        DownloadItem(
            id: sqlite3_column_int64(stmt, 0),
            filePath: string(stmt, 1),
            fileName: string(stmt, 2),
            fileSize: sqlite3_column_int64(stmt, 3),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)),
            modifiedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5)),
            isPinned: sqlite3_column_int(stmt, 6) != 0
        )
    }

    private func encodePaths(_ paths: [String]) throws -> String {
        let data = try JSONEncoder().encode(paths)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    private func execute(_ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errorMessage) != SQLITE_OK {
            let message = errorMessage.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(errorMessage)
            throw ClipDatabaseError.sql(message)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            throw lastError()
        }
        return stmt
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        value.withCString { pointer in
            _ = sqlite3_bind_text(stmt, index, pointer, -1, sqliteTransient)
        }
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String?) {
        if let value {
            bindText(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func string(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let pointer = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: pointer)
    }

    private func optionalString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return string(stmt, index)
    }

    private func lastError() -> ClipDatabaseError {
        let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
        return .sql(message)
    }
}
