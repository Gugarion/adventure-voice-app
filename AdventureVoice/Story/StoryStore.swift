import Foundation

struct StoryMeta: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var chapter = 1
    var chapterComplete = false
    var created = Date()
    var updated = Date()
}

struct VisualEntry: Codable, Identifiable, Hashable {
    var key: String
    var kind: String
    var name: String
    var look: String
    /// File name (in the story's art folder) of an illustration the player picked as this entry's reference.
    var referenceImage: String?
    var id: String { key }
}

struct VisualGuide: Codable, Hashable {
    var style = ""
    var entries: [VisualEntry] = []
    func entry(_ key: String) -> VisualEntry? { entries.first { $0.key == key } }
}

struct Illustration: Codable, Identifiable, Hashable {
    var id = UUID()
    var chapter: Int
    var turn: Int                 // index of the DM turn within the chapter
    var scene: String             // the scene description it was drawn from
    var cast: [String]
    var place: String?
    var file: String
    var backend: String
    var created = Date()
    var chosen = false            // the one kept for that turn in the timeline
}

/// All story data lives in the app's private Application Support folder, which isn't visible in the
/// Files app, so the bible (and its DM Vault) is never browsable on the phone.
final class StoryStore {
    static let shared = StoryStore()
    let root: URL
    private let fm = FileManager.default

    private init() {
        root = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stories", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func dir(_ s: StoryMeta) -> URL { root.appendingPathComponent(s.id.uuidString, isDirectory: true) }
    func artDir(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("art", isDirectory: true) }

    // MARK: Stories

    func stories() -> [StoryMeta] {
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { read(StoryMeta.self, $0.appendingPathComponent("meta.json")) }
            .sorted { $0.updated > $1.updated }
    }

    @discardableResult
    func createStory(title: String, bible: String) -> StoryMeta {
        let s = StoryMeta(title: title)
        try? fm.createDirectory(at: artDir(s), withIntermediateDirectories: true)
        try? fm.createDirectory(at: dir(s).appendingPathComponent("chapters"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: dir(s).appendingPathComponent("bible-history"), withIntermediateDirectories: true)
        save(s)
        saveBible(bible, for: s)
        return s
    }

    func save(_ s: StoryMeta) {
        var s = s
        s.updated = Date()
        write(s, dir(s).appendingPathComponent("meta.json"))
    }

    func delete(_ s: StoryMeta) { try? fm.removeItem(at: dir(s)) }

    // MARK: Bible (contains spoilers: never shown in full)

    func bible(for s: StoryMeta) -> String {
        (try? String(contentsOf: dir(s).appendingPathComponent("bible.md"), encoding: .utf8)) ?? ""
    }

    func saveBible(_ text: String, for s: StoryMeta) {
        let url = dir(s).appendingPathComponent("bible.md")
        if fm.fileExists(atPath: url.path) {      // keep every earlier version, in case a save goes wrong
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let backup = dir(s).appendingPathComponent("bible-history/\(stamp).md")
            try? fm.copyItem(at: url, to: backup)
        }
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// The bible with the DM Vault section cut out, for the "Story notes" screen.
    static func playerView(of bible: String) -> String {
        var out: [Substring] = []
        var skippingLevel: Int?
        for line in bible.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let level = trimmed.prefix { $0 == "#" }.count
            let looksLikeHeading = level > 0 || trimmed.firstMatch(of: #/^\d+\.\s/#) != nil
            if let skip = skippingLevel {
                if level > 0 && level <= skip { skippingLevel = nil } else { continue }
            }
            if looksLikeHeading && trimmed.lowercased().contains("vault") {
                // Unknown structure (numbered line, no markdown heading): hide everything after it.
                skippingLevel = level > 0 ? level : 0
                continue
            }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }

    // MARK: Chapters (the raw API conversation, so a chapter resumes exactly)

    func messages(for s: StoryMeta, chapter: Int) -> [JSON] {
        read([JSON].self, dir(s).appendingPathComponent("chapters/ch\(chapter).json")) ?? []
    }

    func saveMessages(_ m: [JSON], for s: StoryMeta, chapter: Int) {
        write(m, dir(s).appendingPathComponent("chapters/ch\(chapter).json"))
    }

    // MARK: Visual guide (no spoilers; the player can read and edit it)

    func visualGuide(for s: StoryMeta) -> VisualGuide {
        read(VisualGuide.self, dir(s).appendingPathComponent("visual.json")) ?? VisualGuide()
    }

    func saveVisualGuide(_ g: VisualGuide, for s: StoryMeta) {
        write(g, dir(s).appendingPathComponent("visual.json"))
    }

    // MARK: Illustrations

    func illustrations(for s: StoryMeta) -> [Illustration] {
        read([Illustration].self, artDir(s).appendingPathComponent("index.json")) ?? []
    }

    func saveIllustrations(_ list: [Illustration], for s: StoryMeta) {
        write(list, artDir(s).appendingPathComponent("index.json"))
    }

    func imageURL(_ file: String, story s: StoryMeta) -> URL { artDir(s).appendingPathComponent(file) }

    // MARK: Framework (bundled copy plus the player's framework notes)

    var frameworkNotesURL: URL { root.appendingPathComponent("framework-notes.md") }

    func framework() -> String {
        let base = Self.resource("framework", "md") ?? ""
        let notes = (try? String(contentsOf: frameworkNotesURL, encoding: .utf8)) ?? ""
        return notes.isEmpty ? base : base + "\n\n## Framework notes added in the app\n" + notes
    }

    func addFrameworkNote(_ note: String) {
        let line = "- \(note)\n"
        if let h = try? FileHandle(forWritingTo: frameworkNotesURL) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? line.write(to: frameworkNotesURL, atomically: true, encoding: .utf8)
        }
    }

    static func resource(_ name: String, _ ext: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Story bibles bundled in Resources as story-*.md, offered on the library screen.
    static func bundledBibles() -> [(title: String, text: String)] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: nil) ?? []
        return urls.filter { $0.lastPathComponent.hasPrefix("story-") }.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let firstHeading = text.split(separator: "\n").first { $0.hasPrefix("#") }
            let title = firstHeading.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) }
                ?? url.deletingPathExtension().lastPathComponent
            return (title, text)
        }
    }

    // MARK: Helpers

    private func read<T: Decodable>(_ t: T.Type, _ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try? d.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ url: URL) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? e.encode(value).write(to: url, options: .atomic)
    }
}
