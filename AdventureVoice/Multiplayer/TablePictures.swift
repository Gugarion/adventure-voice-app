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

    /// The ids of the pictures on this phone. One look at the folder, for a screen that asks about many.
    static func here(_ story: UUID) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir(story).path)) ?? []
        return Set(names.filter { $0.hasSuffix(".jpg") }.map { String($0.dropLast(4)) })
    }

    static func saved(_ story: UUID) -> [KeptPicture] {
        guard let d = try? Data(contentsOf: dir(story).appendingPathComponent("index.json")) else { return [] }
        return (try? JSONDecoder().decode([KeptPicture].self, from: d)) ?? []
    }

    private static func write(_ list: [KeptPicture], story: UUID) {
        if let d = try? JSONEncoder().encode(list) { try? d.write(to: dir(story).appendingPathComponent("index.json"), options: .atomic) }
    }

    /// `at`: when it was so at the host's: over iCloud, the date of the table it came with.
    static func save(_ jpeg: Data, for p: TablePicture, caption: String?, at: Date, story: UUID) {
        guard (try? jpeg.write(to: url(p.id, story: story))) != nil else { return }
        let line = KeptPicture(id: p.id, key: p.key, name: p.name, caption: caption, saved: at, chapter: p.chapter, turn: p.turn, shows: p.shows)
        write(saved(story).filter { $0.id != p.id } + [line], story: story)
    }

    /// Deletes pictures this phone kept for a table, and their lines in its list.
    static func remove(_ ids: [String], story: UUID) {
        settle(KeptPictures.Settled(kept: saved(story).filter { !ids.contains($0.id) }, gone: ids), story: story)
    }

    /// The list as it should be now (Core/KeptPictures.swift), without the pictures the story no longer has.
    static func settle(_ s: KeptPictures.Settled, story: UUID) {
        write(s.kept, story: story)
        for id in s.gone { try? FileManager.default.removeItem(at: url(id, story: story)) }
    }

    // MARK: Finished chapters' pages

    private static func chapterFolder(_ story: UUID) -> URL { dir(story).appendingPathComponent("chapters", isDirectory: true) }

    /// The pages this phone keeps, by file name: iCloud's (CloudRules.chapterFile), or "3.json" from a host nearby.
    static func chapterFiles(_ story: UUID) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: chapterFolder(story).path))?.filter { CloudRules.chapter(ofFile: $0) != nil } ?? []
    }

    static func chapter(_ number: Int, story: UUID) -> TableChapter? {
        guard let name = chapterFiles(story).first(where: { CloudRules.chapter(ofFile: $0) == number }) else { return nil }
        return TableCodec.decode(TableChapter.self, try? Data(contentsOf: chapterFolder(story).appendingPathComponent(name)))
    }

    /// Keeps a page in place of the one this phone had for that chapter.
    static func keep(_ c: TableChapter, file: String, story: UUID) {
        let folder = chapterFolder(story)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = TableCodec.encode(c), (try? data.write(to: folder.appendingPathComponent(file), options: .atomic)) != nil else { return }
        for old in chapterFiles(story) where old != file && CloudRules.chapter(ofFile: old) == c.page.chapter {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
        }
    }

    static func removeChapters(_ numbers: [Int], story: UUID) {
        for name in chapterFiles(story) where CloudRules.chapter(ofFile: name).map(numbers.contains) == true {
            try? FileManager.default.removeItem(at: chapterFolder(story).appendingPathComponent(name))
        }
    }
}

extension TablePictures {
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
    /// The JPEG to send for a picture id, or nil when it isn't one of this table's pictures.
    func tablePictureData(_ id: String) -> Data? {
        var files = illustrations.map(\.file) + visualGuide.entries.compactMap(\.referenceImage)
        files += world.entries.compactMap(\.picture)
        guard let file = files.first(where: { Self.pictureID($0) == id }) else { return nil }
        if let cached = jpegCache[id] { return cached }
        let data = TablePictures.jpeg(from: imageURL(file: file))
        // An earlier chapter's is asked for once in a while: kept, a look back would push out the ones in play.
        if let data, !illustrations.contains(where: { $0.file == file && $0.chapter < story.chapter }) { jpegCache[id] = data }
        return data
    }
}
