import Foundation
import zlib

struct ZipEntryToAppend {
    let path: String
    let data: Data
}

enum ZipAppenderError: LocalizedError {
    case invalidZipArchive
    case zip64Unsupported
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidZipArchive:
            return "Geçersiz ZIP / IPA arşivi."
        case .zip64Unsupported:
            return "ZIP64 formatı desteklenmiyor."
        case .writeFailed(let msg):
            return "IPA paketleme hatası: \(msg)"
        }
    }
}

final class ZipAppender {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let cdSignature: UInt32 = 0x02014b50
    private static let localSignature: UInt32 = 0x04034b50

    struct CentralDirEntry {
        let name: String
        let compressionMethod: UInt16
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let localHeaderOffset: UInt32
    }

    static func injectMetadataAndSinf(
        into ipaURL: URL,
        metadata: [String: Any]?,
        sinfs: [(id: Int, data: Data)]
    ) throws {
        let handle = try FileHandle(forUpdating: ipaURL)
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else {
            throw ZipAppenderError.invalidZipArchive
        }

        let searchLen = min(fileSize, UInt64(65535 + 22))
        try handle.seek(toOffset: fileSize - searchLen)
        let tailData = handle.readData(ofLength: Int(searchLen))

        guard let eocdRelOffset = findEOCDOffset(in: tailData) else {
            throw ZipAppenderError.invalidZipArchive
        }

        let cdEntryCount = tailData.readUInt16LE(at: eocdRelOffset + 10)
        let cdSize = tailData.readUInt32LE(at: eocdRelOffset + 12)
        let cdOffset = tailData.readUInt32LE(at: eocdRelOffset + 16)

        if cdOffset == 0xFFFFFFFF || cdSize == 0xFFFFFFFF || cdEntryCount == 0xFFFF {
            throw ZipAppenderError.zip64Unsupported
        }

        try handle.seek(toOffset: UInt64(cdOffset))
        let existingCD = handle.readData(ofLength: Int(cdSize))
        let parsedEntries = parseCentralDirectory(existingCD)
        let existingNames = Set(parsedEntries.map { $0.name })

        var entriesToAdd: [ZipEntryToAppend] = []

        if let metadata = metadata, !existingNames.contains("iTunesMetadata.plist") {
            if let plistData = try? PropertyListSerialization.data(
                fromPropertyList: metadata,
                format: .xml,
                options: 0
            ) {
                entriesToAdd.append(ZipEntryToAppend(path: "iTunesMetadata.plist", data: plistData))
            }
        }

        if !sinfs.isEmpty {
            let sinfTargets = resolveSinfPaths(handle: handle, entries: parsedEntries)
            for (index, sinf) in sinfs.enumerated() {
                if index < sinfTargets.count {
                    let targetPath = sinfTargets[index]
                    if !existingNames.contains(targetPath) {
                        entriesToAdd.append(ZipEntryToAppend(path: targetPath, data: sinf.data))
                    }
                }
            }
        }

        guard !entriesToAdd.isEmpty else { return }

        var newCDEntries = Data()
        var currentOffset = cdOffset

        try handle.seek(toOffset: UInt64(cdOffset))

        for entry in entriesToAdd {
            guard let nameData = entry.path.data(using: .utf8) else { continue }
            let crc = computeCRC32(entry.data)
            let dataSize = UInt32(entry.data.count)
            let nameLen = UInt16(nameData.count)

            var localHeader = Data()
            localHeader.appendUInt32LE(localSignature)
            localHeader.appendUInt16LE(20) // version needed
            localHeader.appendUInt16LE(0)  // flags
            localHeader.appendUInt16LE(0)  // STORE (no compression)
            localHeader.appendUInt16LE(0)  // mod time
            localHeader.appendUInt16LE(0)  // mod date
            localHeader.appendUInt32LE(crc)
            localHeader.appendUInt32LE(dataSize)
            localHeader.appendUInt32LE(dataSize)
            localHeader.appendUInt16LE(nameLen)
            localHeader.appendUInt16LE(0)  // extra len
            localHeader.append(nameData)

            handle.write(localHeader)
            handle.write(entry.data)

            var cdRecord = Data()
            cdRecord.appendUInt32LE(cdSignature)
            cdRecord.appendUInt16LE(20) // version made by
            cdRecord.appendUInt16LE(20) // version needed
            cdRecord.appendUInt16LE(0)  // flags
            cdRecord.appendUInt16LE(0)  // STORE
            cdRecord.appendUInt16LE(0)  // mod time
            cdRecord.appendUInt16LE(0)  // mod date
            cdRecord.appendUInt32LE(crc)
            cdRecord.appendUInt32LE(dataSize)
            cdRecord.appendUInt32LE(dataSize)
            cdRecord.appendUInt16LE(nameLen)
            cdRecord.appendUInt16LE(0)  // extra len
            cdRecord.appendUInt16LE(0)  // comment len
            cdRecord.appendUInt16LE(0)  // disk start
            cdRecord.appendUInt16LE(0)  // internal attr
            cdRecord.appendUInt32LE(0)  // external attr
            cdRecord.appendUInt32LE(currentOffset)
            cdRecord.append(nameData)

            newCDEntries.append(cdRecord)
            currentOffset += UInt32(localHeader.count) + dataSize
        }

        let newCDOffset = currentOffset
        let totalCD = existingCD + newCDEntries
        let newEntryCount = cdEntryCount + UInt16(entriesToAdd.count)

        handle.write(totalCD)

        var eocd = Data()
        eocd.appendUInt32LE(eocdSignature)
        eocd.appendUInt16LE(0) // disk number
        eocd.appendUInt16LE(0) // cd start disk
        eocd.appendUInt16LE(newEntryCount)
        eocd.appendUInt16LE(newEntryCount)
        eocd.appendUInt32LE(UInt32(totalCD.count))
        eocd.appendUInt32LE(newCDOffset)
        eocd.appendUInt16LE(0) // comment len

        handle.write(eocd)
        let finalPos = try handle.offset()
        try handle.truncate(atOffset: finalPos)
    }

    private static func findEOCDOffset(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        for i in stride(from: data.count - 22, through: 0, by: -1) {
            if data.readUInt32LE(at: i) == eocdSignature {
                return i
            }
        }
        return nil
    }

    private static func parseCentralDirectory(_ data: Data) -> [CentralDirEntry] {
        var entries: [CentralDirEntry] = []
        var offset = 0
        while offset + 46 <= data.count {
            guard data.readUInt32LE(at: offset) == cdSignature else { break }
            let method = data.readUInt16LE(at: offset + 10)
            let compSize = data.readUInt32LE(at: offset + 20)
            let uncompSize = data.readUInt32LE(at: offset + 24)
            let nameLen = Int(data.readUInt16LE(at: offset + 28))
            let extraLen = Int(data.readUInt16LE(at: offset + 30))
            let commentLen = Int(data.readUInt16LE(at: offset + 32))
            let localOffset = data.readUInt32LE(at: offset + 42)

            let nameStart = offset + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= data.count else { break }

            if let name = String(data: data.subdata(in: nameStart..<nameEnd), encoding: .utf8) {
                entries.append(CentralDirEntry(
                    name: name,
                    compressionMethod: method,
                    compressedSize: compSize,
                    uncompressedSize: uncompSize,
                    localHeaderOffset: localOffset
                ))
            }

            offset = nameEnd + extraLen + commentLen
        }
        return entries
    }

    private static func resolveSinfPaths(handle: FileHandle, entries: [CentralDirEntry]) -> [String] {
        // Find app bundle directory: Payload/<AppName>.app/
        guard let infoEntry = entries.first(where: { entry in
            let parts = entry.name.split(separator: "/")
            return parts.count == 3 && parts[0] == "Payload" && parts[1].hasSuffix(".app") && parts[2] == "Info.plist"
        }) else {
            return []
        }

        let appDir = infoEntry.name.replacingOccurrences(of: "Info.plist", with: "")

        // Prefer SC_Info/Manifest.plist if present
        let manifestPath = appDir + "SC_Info/Manifest.plist"
        if let manifestEntry = entries.first(where: { $0.name == manifestPath }),
           let manifestData = extractEntryData(handle: handle, entry: manifestEntry),
           let plist = try? PropertyListSerialization.propertyList(from: manifestData, format: nil) as? [String: Any],
           let sinfPaths = plist["SinfPaths"] as? [String],
           !sinfPaths.isEmpty {
            return sinfPaths.map { appDir + $0 }
        }

        // Fallback: Info.plist CFBundleExecutable
        if let infoData = extractEntryData(handle: handle, entry: infoEntry),
           let plist = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
           let executable = plist["CFBundleExecutable"] as? String {
            return [appDir + "SC_Info/\(executable).sinf"]
        }

        return []
    }

    private static func extractEntryData(handle: FileHandle, entry: CentralDirEntry) -> Data? {
        do {
            try handle.seek(toOffset: UInt64(entry.localHeaderOffset))
            let header = handle.readData(ofLength: 30)
            guard header.count == 30, header.readUInt32LE(at: 0) == localSignature else {
                return nil
            }
            let nameLen = UInt64(header.readUInt16LE(at: 26))
            let extraLen = UInt64(header.readUInt16LE(at: 28))
            try handle.seek(toOffset: UInt64(entry.localHeaderOffset) + 30 + nameLen + extraLen)
            let raw = handle.readData(ofLength: Int(entry.compressedSize))

            if entry.compressionMethod == 0 {
                return raw
            } else if entry.compressionMethod == 8 {
                return inflateRaw(raw, expectedSize: Int(entry.uncompressedSize))
            }
            return nil
        } catch {
            return nil
        }
    }

    private static func inflateRaw(_ data: Data, expectedSize: Int) -> Data? {
        guard !data.isEmpty else { return Data() }
        var stream = z_stream()
        let initStatus = inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        let bufferSize = max(expectedSize, 4096)
        var output = Data(count: bufferSize)

        let result: Int32 = data.withUnsafeBytes { inputPtr in
            output.withUnsafeMutableBytes { outputPtr in
                guard let inBase = inputPtr.bindMemory(to: Bytef.self).baseAddress,
                      let outBase = outputPtr.bindMemory(to: Bytef.self).baseAddress else {
                    return Z_DATA_ERROR
                }
                stream.next_in = UnsafeMutablePointer(mutating: inBase)
                stream.avail_in = uInt(data.count)
                stream.next_out = outBase
                stream.avail_out = uInt(bufferSize)
                return inflate(&stream, Z_FINISH)
            }
        }

        guard result == Z_STREAM_END || result == Z_OK else { return nil }
        output.count = Int(stream.total_out)
        return output
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { ptr in
            guard let base = ptr.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            return UInt32(crc32(0, base, uInt(data.count)))
        }
    }
}

private extension Data {
    func readUInt16LE(at offset: Int) -> UInt16 {
        let b0 = UInt16(self[offset])
        let b1 = UInt16(self[offset + 1]) << 8
        return b0 | b1
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        let b0 = UInt32(self[offset])
        let b1 = UInt32(self[offset + 1]) << 8
        let b2 = UInt32(self[offset + 2]) << 16
        let b3 = UInt32(self[offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    mutating func appendUInt16LE(_ value: UInt16) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}
