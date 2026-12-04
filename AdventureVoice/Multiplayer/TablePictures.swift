import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// A picture the host's phone shares with everyone at the table: a scene's picture, or the reference
/// sheet of a character, place or vehicle from the visual guide (which players can already see).
/// Only the host draws; other phones fetch what they don't have yet, so phones that join late or come
/// back get the current pictures too, and a re-rolled picture arrives under a new id.
struct TablePicture: Codable, Hashable, Identifiable {
    var id: String               // the picture's file name on the host, without the extension
    var entry: Int?              // the scene it belongs to (TableEntry id)
    var key: String?             // the visual guide entry it shows, for reference sheets
    var name: String?            // that entry's name
}

/// A picture at a table shared over iCloud: the JPEG rides inside a small JSON file (base64).
struct SharedPicture: Codable {
    var jpeg: Data
}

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

    static func saved(_ story: UUID) -> [Saved] {
        guard let d = try? Data(contentsOf: dir(story).appendingPathComponent("index.json")) else { return [] }
        return (try? JSONDecoder().decode([Saved].self, from: d)) ?? []
    }

    static func save(_ jpeg: Data, for p: TablePicture, caption: String?, story: UUID) {
        guard (try? jpeg.write(to: url(p.id, story: story))) != nil else { return }
        var list = saved(story).filter { $0.id != p.id }
        // A player's new face for a reaction replaces the old one, which isn't kept.
        if ReactionFaceRules.isPictureKey(p.key) {
            for old in list where old.key == p.key { try? FileManager.default.removeItem(at: url(old.id, story: story)) }
            list.removeAll { $0.key == p.key }
        }
        list.append(Saved(id: p.id, key: p.key, name: p.name, caption: caption))
        if let d = try? JSONEncoder().encode(list) { try? d.write(to: dir(story).appendingPathComponent("index.json")) }
    }
}

extension GameSession {
    /// The pictures other phones should have: each shown scene's chosen picture, every reference picture
    /// in the visual guide, lore pictures and the players' reaction faces.
    func tablePictures(for entries: [Entry]) -> [TablePicture] {
        var out: [TablePicture] = []
        for e in entries where e.role == .dm {
            guard let turn = e.dmTurn else { continue }
            let pics = pictures(chapter: story.chapter, turn: turn)
            if let p = pics.first(where: \.chosen) ?? pics.last {
                out.append(TablePicture(id: Self.pictureID(p.file), entry: e.id))
            }
        }
        for v in visualGuide.entries {
            if let file = v.referenceImage { out.append(TablePicture(id: Self.pictureID(file), key: v.key, name: v.name)) }
        }
        for l in lore {
            if let file = l.picture { out.append(TablePicture(id: Self.pictureID(file), key: "lore:" + l.id.uuidString, name: l.term)) }
        }
        return out + facePictures()
    }

    nonisolated static func pictureID(_ file: String) -> String { (file as NSString).deletingPathExtension }

    /// The JPEG to send for a picture id, or nil when it isn't one of this table's pictures. A round face goes
    /// as its small PNG instead, so it stays transparent on the other phones (they read either kind).
    func tablePictureData(_ id: String) -> Data? {
        var files = illustrations.map(\.file) + visualGuide.entries.compactMap(\.referenceImage)
        files += lore.compactMap(\.picture) + faceFiles
        guard let file = files.first(where: { Self.pictureID($0) == id }) else { return nil }
        if let cached = jpegCache[id] { return cached }
        let data = ReactionFaceRules.isCutFace(file) ? try? Data(contentsOf: imageURL(file: file))
            : TablePictures.jpeg(from: imageURL(file: file))
        if let data { jpegCache[id] = data }
        return data
    }
}
