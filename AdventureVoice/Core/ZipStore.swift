import Foundation

/// A small reader and writer for ZIP files whose entries are stored as they are (no compression), the
/// container a shared universe travels in (Core/UniversePackage.swift). Pictures are already compressed and the
/// text is small, so nothing is lost by storing, and a plain ZIP opens on every platform the app may run on.
/// Reading is strict, because the file comes from someone else: sizes and counts are capped, every path must
/// stay inside the package, and every entry's checksum must match.
enum ZipStore {
    struct Limits {
        var maxFiles = 4_000
        var maxFileBytes = 64 * 1024 * 1024
        var maxTotalBytes = 300 * 1024 * 1024   // the reader holds a file about three times over while unpacking
        static let standard = Limits()
    }

    enum Problem: Error, Equatable, CustomStringConvertible {
        case notAZip, compressed(String), badPath(String), tooBig(String), tooMany, damaged(String), duplicate(String)

        var description: String {
            switch self {
            case .notAZip: return "This isn't a universe file."
            case .compressed: return "This file was packed by another program, so Adventure Together can't open it."
            case .badPath: return "This file has an entry in a place it isn't allowed, so it wasn't opened."
            case .tooBig(let p): return "\(p) is too big to open."
            case .tooMany: return "This file holds too many pieces to open."
            case .damaged(let p): return "\(p) is damaged."
            case .duplicate(let p): return "\(p) appears twice in this file."
            }
        }
    }

    // MARK: Writing

    /// A ZIP holding `files` (path to contents) in path order, every entry stored.
    static func write(_ files: [String: Data]) -> Data {
        var out = Data()
        var central = Data()
        for path in files.keys.sorted() {
            let data = files[path]!
            let name = Data(path.utf8)
            let crc = crc32(data)
            let offset = UInt32(out.count)
            out.append(le32(0x04034b50))
            out.append(le16(20)); out.append(le16(0x0800)); out.append(le16(0))   // version, UTF-8 names, stored
            out.append(le16(0)); out.append(le16(0x21))                          // time, date (fixed: 1980-01-01)
            out.append(le32(crc)); out.append(le32(UInt32(data.count))); out.append(le32(UInt32(data.count)))
            out.append(le16(UInt16(name.count))); out.append(le16(0))
            out.append(name); out.append(data)

            central.append(le32(0x02014b50))
            central.append(le16(20)); central.append(le16(20)); central.append(le16(0x0800)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0x21))
            central.append(le32(crc)); central.append(le32(UInt32(data.count))); central.append(le32(UInt32(data.count)))
            central.append(le16(UInt16(name.count))); central.append(le16(0)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0)); central.append(le32(0))
            central.append(le32(offset))
            central.append(name)
        }
        let centralStart = UInt32(out.count)
        out.append(central)
        out.append(le32(0x06054b50))
        out.append(le16(0)); out.append(le16(0))
        out.append(le16(UInt16(files.count))); out.append(le16(UInt16(files.count)))
        out.append(le32(UInt32(central.count))); out.append(le32(centralStart))
        out.append(le16(0))
        return out
    }

    // MARK: Reading

    /// Every entry of a stored ZIP, by path. Folders are skipped. Throws when anything is out of bounds.
    static func read(_ zip: Data, limits: Limits = .standard) throws -> [String: Data] {
        let bytes = [UInt8](zip)
        guard bytes.count >= 22 else { throw Problem.notAZip }
        // The end record is in the last 22 + 65,535 bytes (it may carry a comment).
        var end = -1
        var i = bytes.count - 22
        let stop = max(0, bytes.count - 22 - 65_535)
        while i >= stop {
            if u32(bytes, i) == 0x06054b50 { end = i; break }
            i -= 1
        }
        guard end >= 0 else { throw Problem.notAZip }
        let count = Int(u16(bytes, end + 10))
        let centralSize = Int(u32(bytes, end + 12))
        let centralStart = Int(u32(bytes, end + 16))
        guard count <= limits.maxFiles else { throw Problem.tooMany }
        guard centralStart + centralSize <= end else { throw Problem.notAZip }

        var files: [String: Data] = [:]
        var total = 0
        var p = centralStart
        for _ in 0..<count {
            guard p + 46 <= bytes.count, u32(bytes, p) == 0x02014b50 else { throw Problem.notAZip }
            let method = u16(bytes, p + 10)
            let crc = u32(bytes, p + 16)
            let packed = Int(u32(bytes, p + 20))
            let size = Int(u32(bytes, p + 24))
            let nameLen = Int(u16(bytes, p + 28)), extraLen = Int(u16(bytes, p + 30)), commentLen = Int(u16(bytes, p + 32))
            let local = Int(u32(bytes, p + 42))
            guard p + 46 + nameLen <= bytes.count else { throw Problem.notAZip }
            let name = String(decoding: bytes[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            p += 46 + nameLen + extraLen + commentLen
            if name.hasSuffix("/") { continue }
            guard let path = safePath(name) else { throw Problem.badPath(name) }
            guard method == 0, packed == size else { throw Problem.compressed(path) }
            guard size <= limits.maxFileBytes else { throw Problem.tooBig(path) }
            total += size
            guard total <= limits.maxTotalBytes else { throw Problem.tooBig("This file") }
            guard local + 30 <= bytes.count, u32(bytes, local) == 0x04034b50 else { throw Problem.damaged(path) }
            let start = local + 30 + Int(u16(bytes, local + 26)) + Int(u16(bytes, local + 28))
            guard start + size <= bytes.count else { throw Problem.damaged(path) }
            let data = Data(bytes[start..<(start + size)])
            guard crc32(data) == crc else { throw Problem.damaged(path) }
            guard files[path] == nil else { throw Problem.duplicate(path) }
            files[path] = data
        }
        return files
    }

    /// The path as given when it stays inside the package: relative, forward slashes, no "." or ".." parts,
    /// no hidden parts, no control characters. Nil otherwise.
    static func safePath(_ raw: String) -> String? {
        guard !raw.isEmpty, raw.count <= 240, !raw.hasPrefix("/"), !raw.contains("\\"), !raw.contains(":") else { return nil }
        guard !raw.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) else { return nil }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") }) else { return nil }
        return raw
    }

    // MARK: Helpers

    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for b in data { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }

    private static func le16(_ v: UInt16) -> Data { Data([UInt8(v & 0xFF), UInt8(v >> 8)]) }
    private static func le32(_ v: UInt32) -> Data {
        Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8(v >> 24)])
    }
    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
        guard i + 1 < b.count else { return 0 }
        return UInt16(b[i]) | UInt16(b[i + 1]) << 8
    }
    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        guard i + 3 < b.count else { return 0 }
        return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
}
