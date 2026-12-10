import Foundation

/// 极简 ZIP 写入器：只做“存储”模式（不压缩）。
/// docx / xlsx 只是 ZIP 容器，空白文档用存储模式拼出来就够了，
/// 不引入第三方依赖，也不需要磁盘上的模板文件。
struct ZipStoreWriter {
    private struct Entry {
        let name: Data
        let crc: UInt32
        let size: Int
        let offset: UInt32
    }

    private var body = Data()
    private var entries: [Entry] = []
    private let dosTime: UInt16
    private let dosDate: UInt16

    init(date: Date = Date()) {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year: Int = max(1980, parts.year ?? 1980)
        let hour: Int = parts.hour ?? 0
        let minute: Int = parts.minute ?? 0
        let second: Int = (parts.second ?? 0) / 2
        let month: Int = parts.month ?? 1
        let day: Int = parts.day ?? 1

        let time: Int = (hour << 11) | (minute << 5) | second
        let date: Int = ((year - 1980) << 9) | (month << 5) | day
        dosTime = UInt16(time)
        dosDate = UInt16(date)
    }

    mutating func add(_ name: String, _ contents: String) {
        let nameData = Data(name.utf8)
        let payload = Data(contents.utf8)
        let crc = CRC32.checksum(payload)
        let offset = UInt32(body.count)

        body.appendLE(UInt32(0x0403_4B50))
        body.appendLE(UInt16(20))
        body.appendLE(UInt16(0x0800))  // 文件名按 UTF-8 编码
        body.appendLE(UInt16(0))       // 存储，不压缩
        body.appendLE(dosTime)
        body.appendLE(dosDate)
        body.appendLE(crc)
        body.appendLE(UInt32(payload.count))
        body.appendLE(UInt32(payload.count))
        body.appendLE(UInt16(nameData.count))
        body.appendLE(UInt16(0))
        body.append(nameData)
        body.append(payload)

        entries.append(Entry(name: nameData, crc: crc, size: payload.count, offset: offset))
    }

    func finish() -> Data {
        var archive = body
        let centralStart = UInt32(archive.count)
        for entry in entries {
            archive.appendLE(UInt32(0x0201_4B50))
            archive.appendLE(UInt16(20))       // version made by
            archive.appendLE(UInt16(20))       // version needed
            archive.appendLE(UInt16(0x0800))
            archive.appendLE(UInt16(0))
            archive.appendLE(dosTime)
            archive.appendLE(dosDate)
            archive.appendLE(entry.crc)
            archive.appendLE(UInt32(entry.size))
            archive.appendLE(UInt32(entry.size))
            archive.appendLE(UInt16(entry.name.count))
            archive.appendLE(UInt16(0))        // extra
            archive.appendLE(UInt16(0))        // comment
            archive.appendLE(UInt16(0))        // disk
            archive.appendLE(UInt16(0))        // internal attrs
            archive.appendLE(UInt32(0))        // external attrs
            archive.appendLE(entry.offset)
            archive.append(entry.name)
        }
        let centralSize = UInt32(archive.count) - centralStart
        archive.appendLE(UInt32(0x0605_4B50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(centralSize)
        archive.appendLE(centralStart)
        archive.appendLE(UInt16(0))
        return archive
    }
}

private enum CRC32 {
    static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? (0xEDB8_8320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var value: UInt32 = 0xFFFF_FFFF
        for byte in data {
            value = table[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8)
        }
        return value ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
