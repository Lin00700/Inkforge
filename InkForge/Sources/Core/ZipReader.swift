import Foundation

struct ZipEntry: Equatable {
    let name: String
    let compressionMethod: Int
    let crc32: UInt32
    let compressedSize: Int
    let uncompressedSize: Int
    let localHeaderOffset: Int
    let isDirectory: Bool
}

enum ZipError: LocalizedError {
    case notZip
    case damaged(String)
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .notZip: return "这不是一个有效的 ZIP / IPA 文件"
        case .damaged(let detail): return "压缩包已损坏：\(detail)"
        case .unsupported(let detail): return "暂不支持这种压缩方式：\(detail)"
        }
    }
}

/// 只读 ZIP 解析器：读中央目录、按需解压单个条目。
/// 用来在手机上直接拆开 .ipa 看 Info.plist、可执行文件与插件，不依赖第三方库。
final class ZipArchive {

    private let data: Data
    private(set) var entries: [ZipEntry] = []
    private var entryIndex: [String: Int] = [:]

    init(data: Data) throws {
        self.data = data
        try parseCentralDirectory()
    }

    convenience init(url: URL) throws {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        if let size = values.fileSize, size > 900 * 1024 * 1024 {
            throw ZipError.unsupported("文件超过 900 MB，手机上不直接解析")
        }
        let fileData = try Data(contentsOf: url, options: [.mappedIfSafe])
        try self.init(data: fileData)
    }

    func entry(named name: String) -> ZipEntry? {
        guard let index = entryIndex[name] else { return nil }
        return entries[index]
    }

    func firstEntry(where predicate: (ZipEntry) -> Bool) -> ZipEntry? {
        entries.first(where: predicate)
    }

    func data(for entry: ZipEntry) throws -> Data {
        let offset = entry.localHeaderOffset
        guard offset >= 0, offset + 30 <= data.count else {
            throw ZipError.damaged("本地文件头越界：\(entry.name)")
        }
        guard readUInt32(offset) == 0x04034b50 else {
            throw ZipError.damaged("本地文件头签名错误：\(entry.name)")
        }
        let nameLength = Int(readUInt16(offset + 26))
        let extraLength = Int(readUInt16(offset + 28))
        let start = offset + 30 + nameLength + extraLength
        let end = start + entry.compressedSize
        guard start >= 0, end <= data.count, start <= end else {
            throw ZipError.damaged("压缩数据越界：\(entry.name)")
        }
        let payload = data.subdata(in: start..<end)
        switch entry.compressionMethod {
        case 0:
            return payload
        case 8:
            if let decoded = DeflateDecoder.decode(payload, expectedSize: entry.uncompressedSize) {
                return decoded
            }
            throw ZipError.damaged("解压失败：\(entry.name)")
        default:
            throw ZipError.unsupported("compression method \(entry.compressionMethod)")
        }
    }

    func text(for entry: ZipEntry) throws -> String {
        let raw = try data(for: entry)
        return String(data: raw, encoding: .utf8) ?? String(decoding: raw, as: UTF8.self)
    }

    // MARK: - 解析中央目录

    private func parseCentralDirectory() throws {
        guard data.count > 22 else { throw ZipError.notZip }
        let searchLimit = min(data.count, 66_000)
        var eocdOffset = -1
        var i = data.count - 22
        let lowest = data.count - searchLimit
        while i >= lowest {
            if readUInt32(i) == 0x06054b50 {
                eocdOffset = i
                break
            }
            i -= 1
        }
        guard eocdOffset >= 0 else { throw ZipError.notZip }

        var entryCount = Int(readUInt16(eocdOffset + 10))
        var directoryOffset = Int(readUInt32(eocdOffset + 16))

        if entryCount == 0xFFFF || directoryOffset == 0xFFFFFFFF {
            // Zip64 尾记录
            if let locator = findZip64Locator(near: eocdOffset) {
                let zip64Offset = Int(readUInt64(locator + 8))
                if zip64Offset >= 0, zip64Offset + 56 <= data.count, readUInt32(zip64Offset) == 0x06064b50 {
                    let count = Int(readUInt64(zip64Offset + 32))
                    let offset = Int(readUInt64(zip64Offset + 48))
                    if count > 0 { entryCount = count }
                    if offset > 0 { directoryOffset = offset }
                }
            }
        }

        guard directoryOffset >= 0, directoryOffset <= data.count else {
            throw ZipError.damaged("中央目录偏移无效")
        }

        var cursor = directoryOffset
        var parsed = 0
        while parsed < entryCount && cursor + 46 <= data.count {
            guard readUInt32(cursor) == 0x02014b50 else { break }
            let method = Int(readUInt16(cursor + 10))
            let crc = readUInt32(cursor + 16)
            var compressed = Int(readUInt32(cursor + 20))
            var uncompressed = Int(readUInt32(cursor + 24))
            let nameLength = Int(readUInt16(cursor + 28))
            let extraLength = Int(readUInt16(cursor + 30))
            let commentLength = Int(readUInt16(cursor + 32))
            var localOffset = Int(readUInt32(cursor + 42))
            let nameStart = cursor + 46
            guard nameStart + nameLength <= data.count else { throw ZipError.damaged("中央目录文件名越界") }
            let nameData = data.subdata(in: nameStart..<(nameStart + nameLength))
            let name = String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self)

            if compressed == 0xFFFFFFFF || uncompressed == 0xFFFFFFFF || localOffset == 0xFFFFFFFF {
                let extraStart = nameStart + nameLength
                let extraEnd = min(data.count, extraStart + extraLength)
                if extraStart < extraEnd {
                    let extra = data.subdata(in: extraStart..<extraEnd)
                    let values = parseZip64Extra(extra)
                    var v = 0
                    if uncompressed == 0xFFFFFFFF, v < values.count { uncompressed = values[v]; v += 1 }
                    if compressed == 0xFFFFFFFF, v < values.count { compressed = values[v]; v += 1 }
                    if localOffset == 0xFFFFFFFF, v < values.count { localOffset = values[v] }
                }
            }

            let entry = ZipEntry(name: name, compressionMethod: method, crc32: crc,
                                 compressedSize: compressed, uncompressedSize: uncompressed,
                                 localHeaderOffset: localOffset, isDirectory: name.hasSuffix("/"))
            if entryIndex[name] == nil {
                entryIndex[name] = entries.count
                entries.append(entry)
            }
            parsed += 1
            cursor = nameStart + nameLength + extraLength + commentLength
        }

        guard !entries.isEmpty else { throw ZipError.notZip }
    }

    private func findZip64Locator(near eocd: Int) -> Int? {
        var offset = eocd - 20
        let lowest = max(0, eocd - 120)
        while offset >= lowest {
            if readUInt32(offset) == 0x07064b50 { return offset }
            offset -= 1
        }
        return nil
    }

    private func parseZip64Extra(_ extra: Data) -> [Int] {
        var values: [Int] = []
        let bytes = [UInt8](extra)
        var index = 0
        while index + 4 <= bytes.count {
            let tag = Int(bytes[index]) | (Int(bytes[index + 1]) << 8)
            let size = Int(bytes[index + 2]) | (Int(bytes[index + 3]) << 8)
            let bodyStart = index + 4
            guard bodyStart + size <= bytes.count else { break }
            if tag == 0x0001 {
                var p = bodyStart
                while p + 8 <= bodyStart + size {
                    var value = 0
                    for k in 0..<8 {
                        value |= Int(bytes[p + k]) << (8 * k)
                    }
                    values.append(value)
                    p += 8
                }
            }
            index = bodyStart + size
        }
        return values
    }

    private func readUInt16(_ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func readUInt32(_ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset]) | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16) | (UInt32(data[offset + 3]) << 24)
    }

    private func readUInt64(_ offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        var value: UInt64 = 0
        for k in 0..<8 {
            value |= UInt64(data[offset + k]) << (8 * k)
        }
        return value
    }
}
