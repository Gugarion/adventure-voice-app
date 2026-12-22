import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum TablePictures {
    // MARK: Host side

    /// The picture as a JPEG for other phones: at most 1344 pixels across, about 85% quality.
    static func jpeg(from url: URL, limit: Int = 700_000) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1344,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        for quality in [0.85, 0.7, 0.55, 0.4] {
            if let d = encode(image, quality: quality), d.count <= limit { return d }
        }
        return nil
    }

    private static func encode(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    // MARK: Joined phones

    struct Saved: Codable, Hashable, Identifiable {
        var id: String
        var key: String?
        var name: String?
        var caption: String?
        var saved = Date()
    }

    /// Where a joined phone keeps one story's pictures. They stay after leaving, like Memories.
    static func dir(_ story: UUID) -> URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TablePictures", isDirectory: true)
            .appendingPathComponent(story.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func url(_ id: String, story: UUID) -> URL { dir(story).appendingPathComponent(id + ".jpg") }

    static func has(_ id: String, story: UUID) -> Bool { FileManager.default.fileExists(atPath: url(id, story: story).path) }

    /// Deletes pictures this phone kept for a table, and their lines in its list.
    static func remove(_ ids: [String], story: UUID) {
        for id in ids { try? FileManager.default.removeItem(at: url(id, story: story)) }
        let list = saved(story).filter { !ids.contains($0.id) }
        if let d = try? JSONEncoder().encode(list) { try? d.write(to: dir(story).appendingPathComponent("index.json")) }
    }

    static func saved(_ story: UUID) -> [Saved] {
        guard let d = try? Data(contentsOf: dir(story).appendingPathComponent("index.json")) else { return [] }
        return (try? JSONDecoder().decode([Saved].self, from: d)) ?? []
    }

    static func save(_ jpeg: Data, for p: TablePicture, caption: String?, story: UUID) {
        guard (try? jpeg.write(to: url(p.id, story: story))) != nil else { return }
        var list = saved(story).filter { $0.id != p.id }
        list.append(Saved(id: p.id, key: p.key, name: p.name, caption: caption))
        if let d = try? JSONEncoder().encode(list) { try? d.write(to: dir(story).appendingPathComponent("index.json")) }
    }
}

extension TablePictures {
    /// The key a world entry's own picture goes by at the table.
    static func worldKey(_ id: String) -> String { "world:" + id }

    /// The sheets that have arrived on a joined phone, of the speakers it knows, by the speaker's key.
    static func sheets(_ pictures: [TablePicture], of speakers: [String: String], story: UUID) -> [String: URL] {
        let wanted = pictures.filter { p in p.sheet == true && p.key.map { speakers[$0.lowercased()] != nil } == true }
        guard !wanted.isEmpty else { return [:] }
        let folder = dir(story)                 // asked once: this runs each time the screen is drawn
        var out: [String: URL] = [:]
        for p in wanted {
            let file = folder.appendingPathComponent(p.id + ".jpg")
            if let key = p.key?.lowercased(), FileManager.default.fileExists(atPath: file.path) { out[key] = file }
        }
        return out
    }
}

extension GameSession {
    /// The pictures other phones should have: each shown scene's chosen picture, the reference pictures
    /// of the looks that phone may know of and the pictures of the world entries that phone may see (`cards`).
    func tablePictures(for entries: [Entry], cards: [WorldCard]) -> [TablePicture] {
        var out: [TablePicture] = []
        for e in entries where e.role == .dm {
            guard let turn = e.dmTurn else { continue }
            if let p = RepaintRules.current(pictures(chapter: story.chapter, turn: turn)) {
                out.append(TablePicture(id: Self.pictureID(p.file), entry: e.id))
            }
        }
        for v in looks(for: cards) {
            if let file = v.referenceImage {
                out.append(TablePicture(id: Self.pictureID(file), key: v.key, name: v.name, sheet: v.faceSheet == nil ? nil : true))
            }
        }
        for c in cards {
            guard let file = c.picture, !out.contains(where: { $0.id == Self.pictureID(file) }) else { continue }
            out.append(TablePicture(id: Self.pictureID(file), key: TablePictures.worldKey(c.id), name: c.name))
        }
        return out
    }

    nonisolated static func pictureID(_ file: String) -> String { (file as NSString).deletingPathExtension }

    /// The JPEG to send for a picture id, or nil when it isn't one of this table's pictures.
    func tablePictureData(_ id: String) -> Data? {
        var files = illustrations.map(\.file) + visualGuide.entries.compactMap(\.referenceImage)
        files += world.entries.compactMap(\.picture)
        guard let file = files.first(where: { Self.pictureID($0) == id }) else { return nil }
        if let cached = jpegCache[id] { return cached }
        let data = TablePictures.jpeg(from: imageURL(file: file))
        if let data { jpegCache[id] = data }
        return data
    }
}
