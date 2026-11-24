import Foundation

public enum MachOInspectionError: LocalizedError {
    case invalidBinary
    case malformedLoadCommand
    case invalidFatSlice

    public var errorDescription: String? {
        switch self {
        case .invalidBinary: "The selected executable is not a supported Mach-O file."
        case .malformedLoadCommand: "The Mach-O load command table is malformed."
        case .invalidFatSlice: "A universal Mach-O architecture slice is outside the file bounds."
        }
    }
}

public enum MachOEncryptionInspector {
    public static func encryptionIdentifiers(in data: Data) throws -> [UInt32] {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { throw MachOInspectionError.invalidBinary }

        switch Array(bytes.prefix(4)) {
        case [0xcf, 0xfa, 0xed, 0xfe]:
            return try thinSlice(bytes, littleEndian: true, is64Bit: true)
        case [0xce, 0xfa, 0xed, 0xfe]:
            return try thinSlice(bytes, littleEndian: true, is64Bit: false)
        case [0xfe, 0xed, 0xfa, 0xcf]:
            return try thinSlice(bytes, littleEndian: false, is64Bit: true)
        case [0xfe, 0xed, 0xfa, 0xce]:
            return try thinSlice(bytes, littleEndian: false, is64Bit: false)
        case [0xca, 0xfe, 0xba, 0xbe]:
            return try fatSlices(bytes, littleEndian: false, is64BitOffsets: false)
        case [0xbe, 0xba, 0xfe, 0xca]:
            return try fatSlices(bytes, littleEndian: true, is64BitOffsets: false)
        case [0xca, 0xfe, 0xba, 0xbf]:
            return try fatSlices(bytes, littleEndian: false, is64BitOffsets: true)
        case [0xbf, 0xba, 0xfe, 0xca]:
            return try fatSlices(bytes, littleEndian: true, is64BitOffsets: true)
        default:
            throw MachOInspectionError.invalidBinary
        }
    }

    private static func fatSlices(_ bytes: [UInt8], littleEndian: Bool, is64BitOffsets: Bool) throws -> [UInt32] {
        guard bytes.count >= 8 else { throw MachOInspectionError.invalidBinary }
        let count = Int(read32(bytes, at: 4, littleEndian: littleEndian))
        let recordSize = is64BitOffsets ? 32 : 20
        guard count <= 128, 8 + count * recordSize <= bytes.count else { throw MachOInspectionError.invalidFatSlice }

        var identifiers: [UInt32] = []
        for index in 0..<count {
            let record = 8 + index * recordSize
            let offset: UInt64
            let size: UInt64
            if is64BitOffsets {
                offset = read64(bytes, at: record + 8, littleEndian: littleEndian)
                size = read64(bytes, at: record + 16, littleEndian: littleEndian)
            } else {
                offset = UInt64(read32(bytes, at: record + 8, littleEndian: littleEndian))
                size = UInt64(read32(bytes, at: record + 12, littleEndian: littleEndian))
            }
            guard offset <= UInt64(bytes.count), size <= UInt64(bytes.count) - offset else {
                throw MachOInspectionError.invalidFatSlice
            }
            let slice = Array(bytes[Int(offset)..<Int(offset + size)])
            identifiers.append(contentsOf: try encryptionIdentifiers(in: Data(slice)))
        }
        return identifiers
    }

    private static func thinSlice(_ bytes: [UInt8], littleEndian: Bool, is64Bit: Bool) throws -> [UInt32] {
        let headerSize = is64Bit ? 32 : 28
        guard bytes.count >= headerSize else { throw MachOInspectionError.invalidBinary }
        let commandCount = Int(read32(bytes, at: 16, littleEndian: littleEndian))
        var cursor = headerSize
        var identifiers: [UInt32] = []

        for _ in 0..<commandCount {
            guard cursor + 8 <= bytes.count else { throw MachOInspectionError.malformedLoadCommand }
            let command = read32(bytes, at: cursor, littleEndian: littleEndian)
            let size = Int(read32(bytes, at: cursor + 4, littleEndian: littleEndian))
            guard size >= 8, cursor + size <= bytes.count else { throw MachOInspectionError.malformedLoadCommand }
            if command == 0x21 || command == 0x2c {
                guard size >= 20 else { throw MachOInspectionError.malformedLoadCommand }
                identifiers.append(read32(bytes, at: cursor + 16, littleEndian: littleEndian))
            }
            cursor += size
        }
        return identifiers
    }

    private static func read32(_ bytes: [UInt8], at offset: Int, littleEndian: Bool) -> UInt32 {
        let value = UInt32(bytes[offset]) << 24
            | UInt32(bytes[offset + 1]) << 16
            | UInt32(bytes[offset + 2]) << 8
            | UInt32(bytes[offset + 3])
        return littleEndian ? value.byteSwapped : value
    }

    private static func read64(_ bytes: [UInt8], at offset: Int, littleEndian: Bool) -> UInt64 {
        let high = UInt64(read32(bytes, at: offset, littleEndian: littleEndian))
        let low = UInt64(read32(bytes, at: offset + 4, littleEndian: littleEndian))
        return littleEndian ? low << 32 | high : high << 32 | low
    }
}
