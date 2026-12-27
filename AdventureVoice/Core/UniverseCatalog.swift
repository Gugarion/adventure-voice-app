import Foundation

/// The library's list of universes to download, as our site gives it: the list's text with our signatures beside it.
/// Nothing in it counts until a signature fits (`accept`). Each universe is read on its own, so one that this version
/// can't read never hides the others, and fields it doesn't know are ignored.
struct UniverseCatalog: Equatable {
    static let formatName = "adventure-together-library"
    static let currentFormat = 1
    static let maxBytes = 1_000_000
    static let maxUniverses = 1_000

    var number: Int
    /// Public keys that no longer count, as base64. Only the spare key's word is taken for it.
    var retired: [String]
    /// Universes taken out after a complaint, each with the reason.
    var blocked: [UUID: String]
    var universes: [Entry]
    /// Universes in the list that this version can't read. They are still there, for a newer app.
    var unread: Set<UUID> = []

    // MARK: One universe

    struct Entry: Identifiable, Equatable {
        var id: UUID
        var update: Int
        var title: String
        var line: String
        var paragraph: String
        var whatsNew: String?
        var maker: String?
        var license: UniverseManifest.License?
        var tone: UniverseManifest.ToneLabels?
        var ceiling: UniverseManifest.ContentCeiling?
        var counts: UniverseManifest.Counts?
        var highlights: UniverseManifest.Highlights?
        var cover: Cover?
        var files: [File]
        var date: Date?

        /// The newest file this app can open; nil when the universe needs a newer app.
        func file(appVersion: String) -> File? {
            files.filter { $0.format <= UniverseManifest.currentFormat && ($0.lowestApp.map { AppVersion.isAtLeast(appVersion, $0) } ?? true) }
                .max { $0.format < $1.format }
        }
    }

    struct Cover: Equatable, Decodable {
        static let maxBytes = 200_000
        var sha256: String
        var bytes: Int
        var isSound: Bool { UniverseCatalog.isHash(sha256) && (1...Self.maxBytes).contains(bytes) }
    }

    struct File: Equatable, Decodable {
        static let maxBytes = 50_000_000
        static let maxPieces = 100
        /// Each piece is held in memory while it's fetched.
        static let maxPieceBytes = 8_000_000
        /// The package format (UniverseManifest.formatVersion).
        var format: Int
        /// The lowest app version it works in, such as "2.1".
        var lowestApp: String?
        var bytes: Int
        var sha256: String
        /// The hash of the manifest inside.
        var manifest: String
        var pieces: [Piece]

        var isSound: Bool {
            format >= 1 && (1...Self.maxBytes).contains(bytes) && UniverseCatalog.isHash(sha256) && UniverseCatalog.isHash(manifest)
                && (1...Self.maxPieces).contains(pieces.count)
                && pieces.allSatisfy { UniverseCatalog.isHash($0.sha256) && (1...Self.maxPieceBytes).contains($0.bytes) }
                && pieces.reduce(0) { $0 + $1.bytes } == bytes
        }
    }

    struct Piece: Equatable, Decodable {
        var sha256: String
        var bytes: Int
    }

    /// 64 plain hexadecimal characters: it becomes part of an address and of a file's name.
    static func isHash(_ s: String) -> Bool {
        s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    // MARK: Taking a list

    enum Refusal: Error, Equatable {
        /// Not a list, or no signature of ours fits it.
        case unsafe
        /// Older than the list this phone has, or the same number with other content.
        case older
        /// Written for a newer app.
        case newerApp
    }

    /// The last list this phone took.
    struct Taken: Codable, Equatable {
        var number: Int
        var sha256: String
        /// The public key that signed it, as base64. Once that key no longer counts, neither does the number.
        var key: String
    }

    struct Accepted: Equatable {
        var catalog: UniverseCatalog
        var taken: Taken
        /// Every key that no longer counts, with the ones this list takes back.
        var retired: Set<String>
    }

    private struct Envelope: Decodable {
        var list: String
        var signatures: [OfficialSeal.Signature]
    }

    private struct Head: Decodable {
        var format: String
        var formatVersion: Int
        var number: Int
        var retired: [String]?
    }

    /// `keys` are the ones built into the app, `retired` those this phone learned not to trust.
    static func accept(_ envelope: Data, last: Taken?, keys: OfficialKeys, retired: Set<String>) throws -> Accepted {
        guard envelope.count <= maxBytes, let e = try? JSONDecoder().decode(Envelope.self, from: envelope) else { throw Refusal.unsafe }
        let text = Data(e.list.utf8)
        func signed(by keys: OfficialKeys) -> Bool {
            e.signatures.prefix(8).contains { OfficialSeal.check($0, kind: .list, text: text, keys: keys) == .signed(.official) }
        }
        var spareOnly = keys
        spareOnly.main = nil
        let bySpare = signed(by: spareOnly)
        guard bySpare || signed(by: keys.without(retired)) else { throw Refusal.unsafe }
        guard let head = try? JSONDecoder().decode(Head.self, from: text), head.format == formatName else { throw Refusal.unsafe }
        guard head.formatVersion <= currentFormat else { throw Refusal.newerApp }

        // Whoever stole the main key could have signed a list with a huge number. It keeps out nothing once the spare has
        // taken that key back, or the app has another one.
        let goes = bySpare ? Set((head.retired ?? []).prefix(20)) : []
        let taken = Taken(number: head.number, sha256: UniversePackage.sha256(text), key: (bySpare ? keys.spareText : keys.mainText) ?? "")
        let counting = [keys.spareText, keys.without(retired.union(goes)).mainText]
        if let last, counting.contains(last.key), head.number < last.number || (head.number == last.number && taken.sha256 != last.sha256) {
            throw Refusal.older
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(date)
        guard let body = try? decoder.decode(Body.self, from: text) else { throw Refusal.unsafe }
        var seen = Set<UUID>()
        let blocked = Dictionary((body.blocked ?? []).compactMap(\.value).map { ($0.id, UniversePackage.capped($0.reason ?? "", 300)) },
                                 uniquingKeysWith: { a, _ in a })
        let listed = body.universes.prefix(maxUniverses)
        let universes = listed.compactMap(\.entry).filter { blocked[$0.id] == nil && seen.insert($0.id).inserted }
        let unread = Set(listed.compactMap(\.id)).subtracting(seen).subtracting(blocked.keys)
        return Accepted(catalog: UniverseCatalog(number: head.number, retired: head.retired ?? [], blocked: blocked, universes: universes,
                                                 unread: unread),
                        taken: taken, retired: retired.union(goes))
    }

    private struct Body: Decodable {
        var blocked: [IfReadable<Block>]?
        var universes: [Listed]
    }

    /// One place in the list: its universe if this version can read it, and else whose place it is.
    private struct Listed: Decodable {
        var entry: Entry?
        var id: UUID?

        private struct Name: Decodable { var id: UUID }

        init(from decoder: Decoder) throws {
            entry = try? Entry(from: decoder)
            id = entry?.id ?? (try? Name(from: decoder))?.id
        }
    }

    /// A time with or without parts of a second.
    private static func date(_ decoder: Decoder) throws -> Date {
        let c = try decoder.singleValueContainer(), text = try c.decode(String.self)
        let f = ISO8601DateFormatter()
        if let d = f.date(from: text) { return d }
        f.formatOptions.insert(.withFractionalSeconds)
        guard let d = f.date(from: text) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "not a time") }
        return d
    }

    private struct Block: Decodable {
        var id: UUID
        var reason: String?
    }

    /// Something that may be from a newer version: nil when this one can't read it.
    struct IfReadable<T: Decodable>: Decodable {
        var value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
}

extension UniverseCatalog.Entry: Decodable {
    private enum Field: String, CodingKey {
        case id, kind, update, title, line, paragraph, whatsNew, maker, license, tone, ceiling, counts, highlights, cover, files, date
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        func broken(_ f: Field, _ why: String) -> Error { DecodingError.dataCorruptedError(forKey: f, in: c, debugDescription: why) }
        func text(_ f: Field, _ limit: Int) -> String? {
            (try? c.decode(String.self, forKey: f)).map { UniversePackage.capped($0.trimmingCharacters(in: .whitespacesAndNewlines), limit) }
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        func maybe<T: Decodable>(_ t: T.Type, _ f: Field) -> T? { try? c.decode(t, forKey: f) }

        // Only free ones today. Another kind, such as one that is sold, needs an app that knows it.
        guard try c.decode(String.self, forKey: .kind) == "free" else { throw broken(.kind, "unknown") }
        id = try c.decode(UUID.self, forKey: .id)
        update = try c.decode(Int.self, forKey: .update)
        guard update >= 1 else { throw broken(.update, "no number") }
        guard let name = text(.title, 80) else { throw broken(.title, "empty") }
        title = name
        line = text(.line, 200) ?? ""
        paragraph = text(.paragraph, 3_000) ?? ""
        whatsNew = text(.whatsNew, 1_000)
        maker = text(.maker, 80)
        license = maybe(UniverseManifest.License.self, .license)
        tone = maybe(UniverseManifest.ToneLabels.self, .tone)
        // A limit this version doesn't know must not pass for no limit.
        ceiling = try c.decodeIfPresent(UniverseManifest.ContentCeiling.self, forKey: .ceiling)
        counts = maybe(UniverseManifest.Counts.self, .counts)
        highlights = maybe(UniverseManifest.Highlights.self, .highlights)
        cover = maybe(UniverseCatalog.Cover.self, .cover).flatMap { $0.isSound ? $0 : nil }
        files = try c.decode([UniverseCatalog.IfReadable<UniverseCatalog.File>].self, forKey: .files).compactMap(\.value).filter(\.isSound)
        guard !files.isEmpty else { throw broken(.files, "none") }
        date = maybe(Date.self, .date)
    }
}

/// App versions such as "2.0.1", compared number by number.
enum AppVersion {
    static func isAtLeast(_ version: String, _ lowest: String) -> Bool {
        guard let a = parts(version), let b = parts(lowest) else { return false }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return true
    }

    private static func parts(_ s: String) -> [Int]? {
        let p = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return p.contains(nil) ? nil : p.compactMap { $0 }
    }
}

/// Where the library is on our website. A build without a real address has no library online: it asks nothing and shows
/// only what is in the app.
struct LibraryAddress: Hashable {
    let base: URL

    init?(configured: String?) {
        guard let a = JoinAddress(configured: configured) else { return nil }
        base = a.base
    }

    static let current = LibraryAddress(configured: Bundle.main.object(forInfoDictionaryKey: "LibraryAddress") as? String)

    var list: URL { url("list.json") }
    func piece(_ sha256: String) -> URL { url("p/" + sha256) }
    func cover(_ sha256: String) -> URL { url("c/" + sha256 + ".jpg") }

    private func url(_ path: String) -> URL { base.appendingPathComponent("v1/" + path) }
}

/// What the library's lists told this phone for good: keys that no longer count, universes that are blocked, and the number
/// of the newest list.
enum LibraryVerdicts {
    private static let retiredKey = "library.retiredKeys", blockedKey = "library.blocked", takenKey = "library.taken"

    static var retired: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: retiredKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: retiredKey) }
    }

    static var blocked: Set<UUID> {
        get { Set((UserDefaults.standard.stringArray(forKey: blockedKey) ?? []).compactMap(UUID.init(uuidString:))) }
        set { UserDefaults.standard.set(newValue.map(\.uuidString).sorted(), forKey: blockedKey) }
    }

    /// Kept apart from the list itself, so that an older list put back on the phone is still an older one.
    static var taken: UniverseCatalog.Taken? {
        get { UserDefaults.standard.data(forKey: takenKey).flatMap { try? JSONDecoder().decode(UniverseCatalog.Taken.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: takenKey) }
    }

    /// True when one of these files is blocked, or is one kept apart from a blocked one because it has its id.
    static func block(_ files: Set<UUID>) -> Bool {
        blocked.contains { files.contains($0) || files.contains(OfficialSeal.besideID($0)) }
    }

    static let blockedNotice = "We took this universe out of the library after a complaint."
}
