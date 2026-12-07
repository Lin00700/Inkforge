import Foundation

/// 纯 Swift 的 DEFLATE（RFC 1951）解码器。
///
/// ZIP 里的 `.ipa` 条目是裸 deflate 流；系统 Compression 的 ZLIB 模式期待 zlib 包装，
/// 不同系统版本对缺少 Adler-32 尾巴的容忍度也不同。为了在任何 iOS 16 设备上都稳定解包，
/// 这里直接实现 RFC 1951：stored / 固定 Huffman / 动态 Huffman 三种块全部支持。
enum DeflateDecoder {

    struct BitReader {
        let bytes: [UInt8]
        var bitPosition: Int = 0

        init(_ data: Data) {
            self.bytes = [UInt8](data)
        }

        var isAtEnd: Bool { bitPosition >= bytes.count * 8 }

        mutating func bit() -> Int {
            let byteIndex = bitPosition >> 3
            guard byteIndex < bytes.count else { return 0 }
            let bitIndex = bitPosition & 7
            let value = (Int(bytes[byteIndex]) >> bitIndex) & 1
            bitPosition += 1
            return value
        }

        mutating func bits(_ count: Int) -> Int {
            var value = 0
            for index in 0..<count {
                value |= bit() << index
            }
            return value
        }

        mutating func alignToByte() {
            bitPosition = (bitPosition + 7) & ~7
        }

        mutating func byte() -> Int {
            let byteIndex = bitPosition >> 3
            guard byteIndex < bytes.count else { return 0 }
            bitPosition += 8
            return Int(bytes[byteIndex])
        }
    }

    struct Huffman {
        var counts: [Int]
        var symbols: [Int]

        init(lengths: [Int]) {
            var counts = [Int](repeating: 0, count: 16)
            for length in lengths {
                if length > 0 && length < 16 {
                    counts[length] += 1
                }
            }
            var offsets = [Int](repeating: 0, count: 16)
            for index in 1..<15 {
                offsets[index + 1] = offsets[index] + counts[index]
            }
            var symbols = [Int](repeating: 0, count: lengths.count)
            for (symbol, length) in lengths.enumerated() where length > 0 && length < 16 {
                symbols[offsets[length]] = symbol
                offsets[length] += 1
            }
            self.counts = counts
            self.symbols = symbols
        }

        func decode(_ reader: inout BitReader) -> Int? {
            var code = 0
            var first = 0
            var index = 0
            for length in 1...15 {
                code |= reader.bit()
                let count = counts[length]
                if code - first < count {
                    let position = index + (code - first)
                    guard position >= 0, position < symbols.count else { return nil }
                    return symbols[position]
                }
                index += count
                first = (first + count) << 1
                code <<= 1
            }
            return nil
        }
    }

    static let lengthBase: [Int] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27,
                                    31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    static let lengthExtra: [Int] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2,
                                     2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    static let distanceBase: [Int] = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129,
                                      193, 257, 385, 513, 769, 1025, 1537, 2049, 3073,
                                      4097, 6145, 8193, 12289, 16385, 24577]
    static let distanceExtra: [Int] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6,
                                       6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

    /// 解压裸 deflate 数据；失败返回 nil
    static func decode(_ data: Data, expectedSize: Int = 0) -> Data? {
        guard !data.isEmpty else { return Data() }
        var reader = BitReader(data)
        var output: [UInt8] = []
        output.reserveCapacity(max(expectedSize, 4096))
        let sizeLimit = expectedSize > 0 ? expectedSize + 1024 : 512 * 1024 * 1024

        func appendByte(_ byte: UInt8) -> Bool {
            if output.count >= sizeLimit { return false }
            output.append(byte)
            return true
        }

        var blockCount = 0
        while true {
            blockCount += 1
            if blockCount > 100000 { return nil }
            guard !reader.isAtEnd else { break }
            let isFinal = reader.bit()
            let type = reader.bits(2)

            switch type {
            case 0: // 无压缩存储块
                reader.alignToByte()
                let length = reader.byte() | (reader.byte() << 8)
                let complement = reader.byte() | (reader.byte() << 8)
                guard (length ^ 0xFFFF) == complement else { return nil }
                for _ in 0..<length {
                    guard !reader.isAtEnd else { return nil }
                    guard appendByte(UInt8(reader.byte() & 0xFF)) else { return nil }
                }
            case 1: // 固定 Huffman
                var literalLengths = [Int](repeating: 8, count: 288)
                for index in 144...255 { literalLengths[index] = 9 }
                for index in 256...279 { literalLengths[index] = 7 }
                let distanceLengths = [Int](repeating: 5, count: 30)
                guard let ok = inflateBlock(reader: &reader,
                                            literal: Huffman(lengths: literalLengths),
                                            distance: Huffman(lengths: distanceLengths),
                                            output: &output,
                                            limit: sizeLimit) else { return nil }
                if !ok { return nil }
            case 2: // 动态 Huffman
                guard let tables = dynamicTables(&reader) else { return nil }
                guard let ok = inflateBlock(reader: &reader,
                                            literal: tables.literal,
                                            distance: tables.distance,
                                            output: &output,
                                            limit: sizeLimit) else { return nil }
                if !ok { return nil }
            default:
                return nil
            }

            if isFinal == 1 { break }
        }
        return Data(output)
    }

    private static func dynamicTables(_ reader: inout BitReader) -> (literal: Huffman, distance: Huffman)? {
        let literalCount = reader.bits(5) + 257
        let distanceCount = reader.bits(5) + 1
        let codeLengthCount = reader.bits(4) + 4
        guard literalCount <= 288, distanceCount <= 32, codeLengthCount <= 19 else { return nil }

        let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
        var codeLengths = [Int](repeating: 0, count: 19)
        for index in 0..<codeLengthCount {
            codeLengths[order[index]] = reader.bits(3)
        }
        let codeHuffman = Huffman(lengths: codeLengths)

        var lengths: [Int] = []
        lengths.reserveCapacity(literalCount + distanceCount)
        while lengths.count < literalCount + distanceCount {
            guard let symbol = codeHuffman.decode(&reader) else { return nil }
            if symbol < 16 {
                lengths.append(symbol)
            } else if symbol == 16 {
                guard let previous = lengths.last else { return nil }
                let repeatCount = 3 + reader.bits(2)
                for _ in 0..<repeatCount { lengths.append(previous) }
            } else if symbol == 17 {
                let repeatCount = 3 + reader.bits(3)
                for _ in 0..<repeatCount { lengths.append(0) }
            } else if symbol == 18 {
                let repeatCount = 11 + reader.bits(7)
                for _ in 0..<repeatCount { lengths.append(0) }
            } else {
                return nil
            }
            if lengths.count > literalCount + distanceCount { return nil }
        }

        let literalLengths = Array(lengths[0..<literalCount])
        let distanceLengths = Array(lengths[literalCount..<(literalCount + distanceCount)])
        guard literalLengths.contains(where: { $0 > 0 }) else { return nil }
        return (Huffman(lengths: literalLengths), Huffman(lengths: distanceLengths))
    }

    private static func inflateBlock(reader: inout BitReader,
                                     literal: Huffman,
                                     distance: Huffman,
                                     output: inout [UInt8],
                                     limit: Int) -> Bool? {
        while true {
            guard let symbol = literal.decode(&reader) else { return nil }
            if symbol < 256 {
                if output.count >= limit { return nil }
                output.append(UInt8(symbol & 0xFF))
            } else if symbol == 256 {
                return true
            } else {
                let lengthIndex = symbol - 257
                guard lengthIndex >= 0, lengthIndex < lengthBase.count else { return nil }
                let length = lengthBase[lengthIndex] + reader.bits(lengthExtra[lengthIndex])
                guard let distanceSymbol = distance.decode(&reader),
                      distanceSymbol >= 0, distanceSymbol < distanceBase.count else { return nil }
                let backDistance = distanceBase[distanceSymbol] + reader.bits(distanceExtra[distanceSymbol])
                guard backDistance > 0, backDistance <= output.count else { return nil }
                for _ in 0..<length {
                    if output.count >= limit { return nil }
                    output.append(output[output.count - backDistance])
                }
            }
        }
    }
}
