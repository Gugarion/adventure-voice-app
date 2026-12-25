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
    private static func dir(_ story: UUID) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TablePictures", isDirectory: true)
            .appendingPathComponent(story.uuidString, isDirectory: true)
    }

    private static func listFile(_ story: UUID) -> URL { dir(story).appendingPathComponent("index.json") }
    private static func chapterFolder(_ story: UUID) -> URL { dir(story).appendingPathComponent("chapters", isDirectory: true) }

    private static func make(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    static func url(_ id: String, story: UUID) -> URL { dir(story).appendingPathComponent(id + ".jpg") }

    /// What this phone has of a story. The screens ask for it each time they're drawn, so its folder is read once, and
    /// whatever changes the folder below changes this too.
    private struct Shelf {
        let story: UUID
        var list: [KeptPicture]
        var here: Set<String>             // the ids of the pictures
        var chapters: [String: Date]      // the pages' files, and when each was so at the host's

        init(_ story: UUID) {
            let fm = FileManager.default
            self.story = story
            list = (try? Data(contentsOf: listFile(story))).flatMap { try? JSONDecoder().decode([KeptPicture].self, from: $0) } ?? []
            let names = (try? fm.contentsOfDirectory(atPath: dir(story).path)) ?? []
            here = Set(names.filter { $0.hasSuffix(".jpg") }.map { String($0.dropLast(4)) })
            chapters = [:]
            let pages = (try? fm.contentsOfDirectory(at: chapterFolder(story), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for page in pages where CloudRules.chapter(ofFile: page.lastPathComponent) != nil {
                let date = (try? page.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                chapters[page.lastPathComponent] = date ?? .distantPast
            }
        }
    }

    private static let lock = NSLock()
    private static var shelf: Shelf?

    /// `use` runs with the lock held: nothing in it may ask for the shelf again.
    private static func onShelf<T>(_ story: UUID, _ use: (inout Shelf) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        var s = shelf.flatMap { $0.story == story ? $0 : nil } ?? Shelf(story)
        let out = use(&s)
        shelf = s
        return out
    }

    /// The folders were changed by someone else (StorageCleanup): they're read again when next asked for.
    static func forget() {
        lock.lock()
        defer { lock.unlock() }
        shelf = nil
    }

    static func has(_ id: String, story: UUID) -> Bool { here(story).contains(id) }

    /// The ids of the pictures on this phone.
    static func here(_ story: UUID) -> Set<String> { onShelf(story) { $0.here } }

    static func saved(_ story: UUID) -> [KeptPicture] { onShelf(story) { $0.list } }

    private static func write(_ list: [KeptPicture], story: UUID) {
        make(dir(story))
        if let d = try? JSONEncoder().encode(list) { try? d.write(to: listFile(story), options: .atomic) }
    }

    /// `at`: when it was so at the host's: over iCloud, the date of the table it came with.
    static func save(_ jpeg: Data, for p: TablePicture, caption: String?, at: Date, story: UUID) {
        let line = KeptPicture(id: p.id, key: p.key, name: p.name, caption: caption, saved: at, chapter: p.chapter, turn: p.turn, shows: p.shows)
        onShelf(story) { s in
            make(dir(story))
            guard (try? jpeg.write(to: url(p.id, story: story))) != nil else { return }
            s.here.insert(p.id)
            s.list = s.list.filter { $0.id != p.id } + [line]
            write(s.list, story: story)
        }
    }

    /// Deletes pictures this phone kept for a table, and their lines in its list.
    static func remove(_ ids: [String], story: UUID) {
        settle(KeptPictures.Settled(kept: saved(story).filter { !ids.contains($0.id) }, gone: ids), story: story)
    }

    /// The list as it should be now (Core/KeptPictures.swift), without the pictures the story no longer has.
    static func settle(_ now: KeptPictures.Settled, story: UUID) {
        onShelf(story) { s in
            s.list = now.kept
            write(s.list, story: story)
            for id in now.gone {
                try? FileManager.default.removeItem(at: url(id, story: story))
                s.here.remove(id)
            }
        }
    }

    // MARK: Finished chapters' pages

    /// The pages this phone keeps, by file name: iCloud's (CloudRules.chapterFile), or "3.json" from a host nearby.
    /// Each with the date it was so at the host's.
    static func chapterFiles(_ story: UUID) -> [String: Date] { onShelf(story) { $0.chapters } }

    static func chapter(_ number: Int, story: UUID) -> TableChapter? {
        guard let name = chapterFiles(story).keys.first(where: { CloudRules.chapter(ofFile: $0) == number }) else { return nil }
        return TableCodec.decode(TableChapter.self, try? Data(contentsOf: chapterFolder(story).appendingPathComponent(name)))
    }

    /// Keeps a page in place of the one this phone had for that chapter. `at`: as in `save`.
    static func keep(_ c: TableChapter, file: String, at: Date, story: UUID) {
        guard let data = TableCodec.encode(c) else { return }
        onShelf(story) { s in
            let folder = chapterFolder(story), page = folder.appendingPathComponent(file)
            make(folder)
            guard (try? data.write(to: page, options: .atomic)) != nil else { return }
            try? FileManager.default.setAttributes([.modificationDate: at], ofItemAtPath: page.path)
            drop(from: &s) { $0 != file && CloudRules.chapter(ofFile: $0) == c.page.chapter }
            s.chapters[file] = at
        }
    }

    static func removeChapters(_ numbers: [Int], story: UUID) {
        onShelf(story) { s in
            drop(from: &s) { CloudRules.chapter(ofFile: $0).map(numbers.contains) == true }
        }
    }

    private static func drop(from s: inout Shelf, pages gone: (String) -> Bool) {
        for name in s.chapters.keys.filter(gone) {
            try? FileManager.default.removeItem(at: chapterFolder(s.story).appendingPathComponent(name))
            s.chapters[name] = nil
        }
    }
}

extension TablePictures {
    /// The sheets that have arrived on a joined phone, of the speakers it knows, by the speaker's key.
    static func sheets(_ pictures: [TablePicture], of speakers: [String: String], story: UUID) -> [String: URL] {
        let wanted = pictures.filter { p in p.sheet == true && p.key.map { speakers[$0.lowercased()] != nil } == true }
        guard !wanted.isEmpty else { return [:] }
        let arrived = here(story)
        return wanted.reduce(into: [:]) { out, p in
            if let key = p.key?.lowercased(), arrived.contains(p.id) { out[key] = url(p.id, story: story) }
        }
    }
}

extension GameSession {
    /// The JPEG to send for a picture id, or nil when it isn't one of this table's pictures.
    func tablePictureData(_ id: String) async -> Data? {
        var files = illustrations.map(\.file) + visualGuide.entries.compactMap(\.referenceImage)
        files += world.entries.compactMap(\.picture)
        guard let file = files.first(where: { Self.pictureID($0) == id }) else { return nil }
        if let cached = jpegCache[id] { return cached }
        let url = imageURL(file: file)
        let data = await Task.detached(priority: .utility) { TablePictures.jpeg(from: url) }.value
        // An earlier chapter's is asked for once in a while: kept, a look back would push out the ones in play.
        if let data, !illustrations.contains(where: { $0.file == file && $0.chapter < story.chapter }) { jpegCache[id] = data }
        return data
    }
}
