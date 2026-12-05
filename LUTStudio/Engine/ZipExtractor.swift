import Foundation
import Compression

enum ZipExtractorError: LocalizedError {
    case invalidArchive
    case unsupportedCompression(UInt16)
    case decompressionFailed
    case noLUTFilesFound

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "压缩包格式无效或已损坏。"
        case .unsupportedCompression(let method):
            return "不支持的 ZIP 压缩算法（方式 \(method)）。"
        case .decompressionFailed:
            return "ZIP 解压失败。"
        case .noLUTFilesFound:
            return "压缩包内未找到 .cube 或 .vlt 文件。"
        }
    }
}

struct ExtractedLUTFile {
    let fileName: String
    let data: Data
}

enum ZipExtractor {
    static func extractLUTFiles(from zipData: Data) throws -> [ExtractedLUTFile] {
        guard zipData.count >= 22 else {
            throw ZipExtractorError.invalidArchive
        }

        // Locate End of Central Directory (0x06054b50) scanning backwards
        let minOffset = max(0, zipData.count - 65557)
        var eocdOffset: Int?
        var cursor = zipData.count - 22
        while cursor >= minOffset {
            if readUInt32(zipData, at: cursor) == 0x06054b50 {
                eocdOffset = cursor
                break
            }
            cursor -= 1
        }

        guard let eocd = eocdOffset else {
            throw ZipExtractorError.invalidArchive
        }

        let totalEntries = Int(readUInt16(zipData, at: eocd + 10))
        let centralDirOffset = Int(readUInt32(zipData, at: eocd + 16))
        guard centralDirOffset >= 0, centralDirOffset < zipData.count else {
            throw ZipExtractorError.invalidArchive
        }

        var results: [ExtractedLUTFile] = []
        var cdCursor = centralDirOffset

        for _ in 0..<totalEntries {
            guard cdCursor + 46 <= zipData.count,
                  readUInt32(zipData, at: cdCursor) == 0x02014b50 else {
                break
            }

            let compressionMethod = readUInt16(zipData, at: cdCursor + 10)
            let compressedSize = Int(readUInt32(zipData, at: cdCursor + 20))
            let uncompressedSize = Int(readUInt32(zipData, at: cdCursor + 24))
            let fileNameLen = Int(readUInt16(zipData, at: cdCursor + 28))
            let extraLen = Int(readUInt16(zipData, at: cdCursor + 30))
            let commentLen = Int(readUInt16(zipData, at: cdCursor + 32))
            let localHeaderOffset = Int(readUInt32(zipData, at: cdCursor + 42))

            let nameStart = cdCursor + 46
            let nameEnd = nameStart + fileNameLen
            guard nameEnd <= zipData.count else { break }

            let nameData = zipData.subdata(in: nameStart..<nameEnd)
            let rawName = decodeFileName(nameData)
            cdCursor = nameEnd + extraLen + commentLen

            // Skip directories and macOS resource forks
            if rawName.hasSuffix("/") || rawName.contains("__MACOSX/") {
                continue
            }

            let baseName = (rawName as NSString).lastPathComponent
            if baseName.hasPrefix(".") { continue }

            let ext = (baseName as NSString).pathExtension.lowercased()
            guard ext == "cube" || ext == "vlt" else { continue }

            guard localHeaderOffset + 30 <= zipData.count,
                  readUInt32(zipData, at: localHeaderOffset) == 0x04034b50 else {
                continue
            }

            let localNameLen = Int(readUInt16(zipData, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16(zipData, at: localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + compressedSize
            guard dataStart >= 0, dataEnd <= zipData.count else { continue }

            let compressedSlice = zipData.subdata(in: dataStart..<dataEnd)
            let fileData: Data

            switch compressionMethod {
            case 0: // Stored
                fileData = compressedSlice
            case 8: // Deflate
                fileData = try inflateDeflate(compressedSlice, expectedSize: max(uncompressedSize, 1024))
            default:
                throw ZipExtractorError.unsupportedCompression(compressionMethod)
            }

            results.append(ExtractedLUTFile(fileName: baseName, data: fileData))
        }

        if results.isEmpty {
            throw ZipExtractorError.noLUTFilesFound
        }
        return results
    }

    private static func inflateDeflate(_ source: Data, expectedSize: Int) throws -> Data {
        var capacity = max(expectedSize + 64, source.count * 4)
        for _ in 0..<5 {
            var destination = Data(count: capacity)
            let decodedCount = source.withUnsafeBytes { srcPtr -> Int in
                guard let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return destination.withUnsafeMutableBytes { dstPtr -> Int in
                    guard let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(
                        dstBase,
                        capacity,
                        srcBase,
                        source.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && decodedCount < capacity {
                destination.count = decodedCount
                return destination
            }
            capacity *= 2
        }
        throw ZipExtractorError.decompressionFailed
    }

    private static func decodeFileName(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        let gbEncoding = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        if let gbk = String(data: data, encoding: String.Encoding(rawValue: gbEncoding)) {
            return gbk
        }
        return String(data: data, encoding: .isoLatin1) ?? "lut_file"
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset]) |
        (UInt32(data[offset + 1]) << 8) |
        (UInt32(data[offset + 2]) << 16) |
        (UInt32(data[offset + 3]) << 24)
    }
}
