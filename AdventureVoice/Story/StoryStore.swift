import Foundation

struct StoryMeta: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var chapter = 1
    var chapterComplete = false
    var created = Date()
    var updated = Date()
    // Added in v0.4 (optional so older saved stories still load)
    var universeID: UUID?
    var universeSummary: String?      // the DM's spoiler-free summary for other stories in the universe
    var openingNote: String?          // extra words for the first "Begin Chapter 1" (e.g. quick start)
    var contextTokens: Int?           // how big this chapter's conversation was at the last turn, in tokens
}

/// A shared world that several stories (and series) can live in.
struct UniverseMeta: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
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
    /// How a speaking character sounds, from the DM ("female, 40s, low and gravelly, Scottish").
    var voice: String?
    /// True when the reference picture is a reference sheet drawn on the PC (rather than a picked scene).
    var sheet: Bool? = nil
    var id: String { key }
}

/// A picture asked for and not in yet, kept with the story until it arrives.
struct PendingArt: Codable, Hashable, Identifiable {
    var id = UUID()
    var promptID: String?         // ComfyUI's job id, once the PC has it
    var tag = String(UUID().uuidString.prefix(8)).lowercased()   // part of the picture's file name on the PC
    var created = Date()
    // A scene's picture
    var chapter: Int?
    var turn: Int?
    var scene: String?
    var cast: [String]?
    var place: String?
    // Or a reference sheet
    var key: String?
    var look: String?
    // Or the picture for a lore entry (`scene` holds its term)
    var lore: UUID? = nil

    var label: String { key != nil ? "Reference sheet" : lore != nil ? "Lore: \(scene ?? "")" : (scene ?? "A scene") }
}

/// One entry in the story's lore glossary: a name or term from the world, with what the player has
/// learned about it. It never holds anything from the DM Vault, so everyone at the table can read it.
struct LoreEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var term: String
    var aliases: [String]? = nil          // other ways the story refers to it ("the Reach")
    var description: String
    var key: String? = nil                // its visual guide entry, when it has one
    var picture: String? = nil            // a picture painted for it (file in the story's art folder)
    var updated = Date()

    /// Every name it's linked by in the story text, longest first.
    var names: [String] {
        ([term] + (aliases ?? [])).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 3 }.sorted { $0.count > $1.count }
    }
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

    lazy var universeRoot: URL = {
        let u = root.deletingLastPathComponent().appendingPathComponent("Universes", isDirectory: true)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    func dir(_ s: StoryMeta) -> URL { root.appendingPathComponent(s.id.uuidString, isDirectory: true) }
    func artDir(_ s: StoryMeta) -> URL { dir(s).appendingPathComponent("art", isDirectory: true) }

    // MARK: Stories

    func stories() -> [StoryMeta] {
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { read(StoryMeta.self, $0.appendingPathComponent("meta.json")) }
            .sorted { $0.updated > $1.updated }
    }

    @discardableResult
    func createStory(title: String, bible: String, universe: UniverseMeta? = nil, openingNote: String? = nil) -> StoryMeta {
        var s = StoryMeta(title: title)
        s.universeID = universe?.id
        s.openingNote = openingNote
        try? fm.createDirectory(at: artDir(s), withIntermediateDirectories: true)
        try? fm.createDirectory(at: dir(s).appendingPathComponent("chapters"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: dir(s).appendingPathComponent("bible-history"), withIntermediateDirectories: true)
        save(s)
        saveBible(bible, for: s)
        // A new story in a universe inherits the universe's art style and established looks.
        if let universe, let sibling = stories(in: universe).first(where: { $0.id != s.id && !visualGuide(for: $0).entries.isEmpty }) {
            saveVisualGuide(visualGuide(for: sibling), for: s)
        }
        return s
    }

    func save(_ s: StoryMeta) {
        var s = s
        s.updated = Date()
        write(s, dir(s).appendingPathComponent("meta.json"))
    }

    func delete(_ s: StoryMeta) { try? fm.removeItem(at: dir(s)) }

    func stories(in universe: UniverseMeta?) -> [StoryMeta] {
        stories().filter { $0.universeID == universe?.id }
    }

    // MARK: Universes (their bibles contain a Universe Vault: never shown in full)

    func dir(_ u: UniverseMeta) -> URL { universeRoot.appendingPathComponent(u.id.uuidString, isDirectory: true) }

    func universes() -> [UniverseMeta] {
        let dirs = (try? fm.contentsOfDirectory(at: universeRoot, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { read(UniverseMeta.self, $0.appendingPathComponent("universe.json")) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func universe(_ id: UUID?) -> UniverseMeta? {
        guard let id else { return nil }
        return read(UniverseMeta.self, universeRoot.appendingPathComponent("\(id.uuidString)/universe.json"))
    }

    @discardableResult
    func createUniverse(name: String) -> UniverseMeta {
        let u = UniverseMeta(name: name)
        try? fm.createDirectory(at: dir(u).appendingPathComponent("history"), withIntermediateDirectories: true)
        save(u)
        return u
    }

    func save(_ u: UniverseMeta) {
        var u = u
        u.updated = Date()
        write(u, dir(u).appendingPathComponent("universe.json"))
    }

    /// Deletes the universe's shared bible. Its stories are kept and become standalone.
    func delete(_ u: UniverseMeta) {
        for var s in stories(in: u) { s.universeID = nil; save(s) }
        try? fm.removeItem(at: dir(u))
    }

    func universeBible(_ u: UniverseMeta) -> String {
        (try? String(contentsOf: dir(u).appendingPathComponent("universe-bible.md"), encoding: .utf8)) ?? ""
    }

    func saveUniverseBible(_ text: String, for u: UniverseMeta) {
        let url = dir(u).appendingPathComponent("universe-bible.md")
        if fm.fileExists(atPath: url.path) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try? fm.createDirectory(at: dir(u).appendingPathComponent("history"), withIntermediateDirectories: true)
            try? fm.copyItem(at: url, to: dir(u).appendingPathComponent("history/\(stamp).md"))
        }
        try? text.write(to: url, atomically: true, encoding: .utf8)
        save(u)
    }

    /// What the DM sees about a universe: its bible plus spoiler-free summaries of its other stories.
    func universeContext(for story: StoryMeta) -> String? {
        guard let u = universe(story.universeID) else { return nil }
        let bible = universeBible(u).trimmingCharacters(in: .whitespacesAndNewlines)
        var text = "# Universe: \(u.name)\n\n"
        text += bible.isEmpty ? "(The universe bible is empty: this is a new universe. Build it during session zero.)" : bible
        let others = stories(in: u).filter { $0.id != story.id }.sorted { $0.created < $1.created }
        text += "\n\n## Other stories in this universe\n"
        if others.isEmpty { text += "(none yet: this is the first story here)" }
        for o in others {
            let summary = o.universeSummary?.trimmingCharacters(in: .whitespacesAndNewlines)
            text += "\n- \(o.title) (chapter \(o.chapter)): " + ((summary?.isEmpty == false) ? summary! : "no summary yet.")
        }
        return text
    }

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

    // MARK: Lore glossary (no spoilers) and the host's notes for the DM

    func lore(for s: StoryMeta) -> [LoreEntry] {
        read([LoreEntry].self, dir(s).appendingPathComponent("lore.json")) ?? []
    }

    func saveLore(_ l: [LoreEntry], for s: StoryMeta) {
        write(l, dir(s).appendingPathComponent("lore.json"))
    }

    /// Every pronunciation that applies to a story: its own, its universe's, and the ones for every story,
    /// each marked with where it's kept.
    func pronunciations(for s: StoryMeta) -> [Pronunciation] {
        func load(_ url: URL, _ scope: Pronunciation.Scope) -> [Pronunciation] {
            (read([Pronunciation].self, url) ?? []).map { var p = $0; p.scope = scope; return p }
        }
        var all = load(dir(s).appendingPathComponent("pronunciations.json"), .story)
        if let u = universe(s.universeID) { all += load(dir(u).appendingPathComponent("pronunciations.json"), .universe) }
        all += load(globalPronunciationsURL, .everywhere)
        return all
    }

    /// Saves each entry where it belongs: with the story, its universe, or for every story.
    func savePronunciations(_ p: [Pronunciation], for s: StoryMeta) {
        let u = universe(s.universeID)
        func scope(_ x: Pronunciation) -> Pronunciation.Scope { x.where_ == .universe && u == nil ? .story : x.where_ }
        write(p.filter { scope($0) == .story }, dir(s).appendingPathComponent("pronunciations.json"))
        if let u { write(p.filter { scope($0) == .universe }, dir(u).appendingPathComponent("pronunciations.json")) }
        write(p.filter { scope($0) == .everywhere }, globalPronunciationsURL)
    }

    /// Next to the framework notes, so backups carry it the same way.
    var globalPronunciationsURL: URL { root.appendingPathComponent("pronunciations.json") }

    /// Adds entries for every story from a backup that aren't here yet.
    func mergeGlobalPronunciations(_ data: Data) {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        guard let incoming = try? d.decode([Pronunciation].self, from: data) else { return }
        var have = read([Pronunciation].self, globalPronunciationsURL) ?? []
        let terms = Set(have.map(\.term))
        have += incoming.filter { !terms.contains($0.term) }
        write(have, globalPronunciationsURL)
    }

    /// Out-of-game changes the host asked for, waiting to go to the DM with the next turn.
    func hostNotes(for s: StoryMeta) -> [String] {
        read([String].self, dir(s).appendingPathComponent("host-notes.json")) ?? []
    }

    func saveHostNotes(_ n: [String], for s: StoryMeta) {
        write(n, dir(s).appendingPathComponent("host-notes.json"))
    }

    // MARK: Character voices

    /// Each speaker's voice by visual guide key, so a character always sounds the same.
    func voices(for s: StoryMeta) -> [String: VoiceProfile] {
        read([String: VoiceProfile].self, dir(s).appendingPathComponent("voices.json")) ?? [:]
    }

    func saveVoices(_ v: [String: VoiceProfile], for s: StoryMeta) {
        write(v, dir(s).appendingPathComponent("voices.json"))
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
