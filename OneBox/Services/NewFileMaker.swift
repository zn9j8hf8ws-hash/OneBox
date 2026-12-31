import Foundation

enum NewFileError: LocalizedError {
    case notWritable
    case tooManyDuplicates
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .notWritable:
            return "当前位置不允许新建文件，请换一个文件夹，或在系统设置里允许 OneBox 访问。"
        case .tooManyDuplicates:
            return "同名文件太多，请先清理一下这个文件夹。"
        case .writeFailed(let reason):
            return "新建失败：\(reason)"
        }
    }
}

/// 在当前目录生成空白文件。不依赖任何模板资源，docx / xlsx 的最小结构在运行时拼出来。
enum NewFileMaker {
    static func make(kind: NewFileKind, in directory: URL) throws -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              FileManager.default.isWritableFile(atPath: directory.path) else {
            throw NewFileError.notWritable
        }

        let target = try uniqueURL(for: kind, in: directory)
        do {
            try data(for: kind).write(to: target, options: .withoutOverwriting)
        } catch {
            throw NewFileError.writeFailed(error.localizedDescription)
        }
        return target
    }

    /// 新建表格.xlsx → 新建表格2.xlsx → 新建表格3.xlsx …，判断时忽略大小写。
    static func uniqueURL(for kind: NewFileKind, in directory: URL) throws -> URL {
        let taken = Set(
            (try? FileManager.default.contentsOfDirectory(atPath: directory.path))?
                .map { $0.lowercased() } ?? []
        )
        for index in 1...99 {
            let name = index == 1 ? kind.baseName : "\(kind.baseName)\(index)"
            let candidate = "\(name).\(kind.rawValue)"
            guard !taken.contains(candidate.lowercased()) else { continue }
            return directory.appendingPathComponent(candidate)
        }
        throw NewFileError.tooManyDuplicates
    }

    private static func data(for kind: NewFileKind) -> Data {
        switch kind {
        case .text, .markdown:
            return Data()
        case .document:
            return documentData()
        case .spreadsheet:
            return spreadsheetData()
        }
    }

    // MARK: - 最小的空白 docx / xlsx

    private static func documentData() -> Data {
        var zip = ZipStoreWriter()
        zip.add("[Content_Types].xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>
        """)
        zip.add("_rels/.rels", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>
        """)
        zip.add("word/document.xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p/><w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1800" w:bottom="1440" w:left="1800" w:header="851" w:footer="992" w:gutter="0"/></w:sectPr></w:body></w:document>
        """)
        return zip.finish()
    }

    private static func spreadsheetData() -> Data {
        var zip = ZipStoreWriter()
        zip.add("[Content_Types].xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>
        """)
        zip.add("_rels/.rels", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
        """)
        zip.add("xl/workbook.xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>
        """)
        zip.add("xl/_rels/workbook.xml.rels", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>
        """)
        zip.add("xl/worksheets/sheet1.xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData/></worksheet>
        """)
        return zip.finish()
    }
}
