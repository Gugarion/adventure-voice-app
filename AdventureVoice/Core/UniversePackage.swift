import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// A shared universe: the setting of a story (who and what exists, how it looks and sounds, how it works),
/// packed into one `.atworld` file to give to friends or to start new stories from. It never carries a
/// playthrough: no chapters, no players, nothing drawn from a real person. The file is a stored ZIP
/// (Core/ZipStore.swift) with this manifest at its root; Engine/UniverseLibrary.swift packs and unpacks it.
struct UniverseManifest: Codable, Hashable {
    /// The newest format this app reads. Raise it when a change means an older app can't read the new files, and add
    /// a step to UniversePackage.migrate for the files of the version before. 2 added eras (universe/timeline.json);
    /// a file that doesn't need them is still written as 1, so older apps can open it (UniversePackage.format).
    static let currentFormat = 2
    static let fileExtension = "atworld"
    static let formatName = "adventure-together-universe"

    var format = UniverseManifest.formatName
    var formatVersion = 1
    /// Only universes are made today. Modules (a planned story in a universe) and pre-written adventures (no AI
    /// while playing) are reserved so older apps can say they need an update instead of misreading them.
    var type: PackageType = .universe
    /// Stays the same for every version of this universe; a copy someone changes for themself gets a new one.
    var id = UUID()
    var version = 1
    var title: String
    var blurb = ""
    var whatsNew: String? = nil
    /// The name the creator chose to be credited by, if any. Never filled in from an account.
    var penName: String? = nil
    var license: License = .shareRemix
    /// The universes this one was made from, oldest first, so credit travels with every copy.
    var basedOn: [Ancestor] = []
    var secrets: SecretMode = .settingOnly
    var tone = ToneLabels()
    /// A limit every table playing here keeps, whatever its own settings (a kids-only universe).
    var ceiling: ContentCeiling? = nil
    /// Outside universes this one borrows from by name (a kind card's source), which makes it a fan world.
    var fanSources: [String] = []
    var pictureGroups: [PictureGroup] = []
    var counts = Counts()
    /// Names a preview shows, all from what the players may know.
    var highlights = Highlights()
    var madeWith = ""
    var created = Date()
    /// Every other file in the package, with its size and SHA-256, checked on import.
    var files: [FileEntry] = []

    enum PackageType: String, Codable, CaseIterable { case universe, module, adventure }

    enum SecretMode: String, Codable, CaseIterable {
        /// Only what the players have learned or everyone in the world knows.
        case settingOnly
        /// Also the DM's secrets and hidden entries, in a sealed part only the DM reads.
        case sealed
    }

    enum License: String, Codable, CaseIterable {
        case shareRemix, shareAsIs, friendsOnly, curated

        var label: String {
            switch self {
            case .shareRemix: return "Share and remix, with credit"
            case .shareAsIs: return "Share as is, with credit"
            case .friendsOnly: return "Just for my friends"
            case .curated: return "Remix and share with credit, not for sale"
            }
        }
        var legal: String {
            switch self {
            case .shareRemix: return "CC BY 4.0"
            case .shareAsIs: return "CC BY-ND 4.0"
            case .friendsOnly: return "Personal use, no resharing"
            case .curated: return "CC BY-NC 4.0"
            }
        }
        /// Whether the app offers to export it again (as is, or as someone's own version).
        var allowsReshare: Bool { self != .friendsOnly }
        var allowsOwnVersion: Bool { self == .shareRemix || self == .curated }
    }

    struct Ancestor: Codable, Hashable {
        var id: UUID
        var version: Int
        var title: String
        var penName: String? = nil
    }

    /// How strong a universe gets, 0 (none) to 3 (intense), the same scale as the players' content dials.
    struct ToneLabels: Codable, Hashable {
        var violence = 1
        var dark = 1
        var romance = 1
        var horror = 0

        static let levels = ["None", "Light", "Moderate", "Intense"]

        var lines: [(String, String)] {
            [("Violence", violence), ("Dark themes", dark), ("Romance", romance), ("Horror", horror)]
                .map { ($0.0, Self.levels[max(0, min(3, $0.1))]) }
        }
    }

    enum ContentCeiling: String, Codable, CaseIterable {
        case kidsOnly

        var label: String { "Kids only" }
        /// What the DM is told on every turn in a universe with this ceiling. The table can't loosen it.
        var dmRule: String {
            "This universe is for children. Keep every scene, character and choice suitable for young kids: no romance, no gore or injury detail, no frightening horror, no cruelty, no swearing, no alcohol or drugs. Conflict is playful and resolved kindly. This limit can't be changed by anyone at the table."
        }
        /// The content dial levels (ContentDial order) the table may not go above.
        var maxDials: [String: Int] { ["violence": 1, "romance": 0, "horror": 0, "gore": 0, "dark themes": 0] }
    }

    enum PictureGroup: String, Codable, CaseIterable, Identifiable {
        case characters, kinds, designs, places, things
        var id: String { rawValue }
        var label: String {
            switch self {
            case .characters: return "Character sheets"
            case .kinds: return "Kind and species sheets"
            case .designs: return "Designs"
            case .places: return "Places"
            case .things: return "Vehicles, creatures and things"
            }
        }
    }

    struct Counts: Codable, Hashable {
        var entries = 0
        var people = 0
        var kinds = 0
        var places = 0
        var designs = 0
        var pictures = 0
        var voices = 0
        /// Entries and secrets in the sealed part: shown only as "some surprises".
        var sealed = 0
    }

    struct Highlights: Codable, Hashable {
        var kinds: [String] = []
        var houses: [String] = []
        var places: [String] = []
        var people: [String] = []
        var designs: [String] = []
        var style = ""
    }

    struct FileEntry: Codable, Hashable {
        var path: String
        var bytes: Int
        var sha256: String
    }

    var isFanWorld: Bool { !fanSources.isEmpty }
}

/// The package's fixed layout and its checks.
enum UniversePackage {
    static let manifestPath = "manifest.json"
    static let worldPath = "universe/world.json"
    static let guidePath = "universe/looks.json"
    static let timelinePath = "universe/timeline.json"
    static let voicesPath = "universe/voices.json"
    static let biblePath = "universe/bible.md"
    static let pronunciationsPath = "universe/pronunciations.json"
    static let sealedPath = "sealed/secrets.bin"
    static let coverPath = "preview/cover.jpg"
    static let artFolder = "art/"
    static let voiceClipFolder = "voices/"

    /// Paths the app reads. Anything else in a package is ignored.
    static func isKnown(_ path: String) -> Bool {
        [manifestPath, worldPath, guidePath, timelinePath, voicesPath, biblePath, pronunciationsPath, sealedPath, coverPath].contains(path)
            || (path.hasPrefix(artFolder) && isPicture(path)) || (path.hasPrefix(voiceClipFolder) && (path.hasSuffix(".wav") || path.hasSuffix(".json")))
    }

    static func isPicture(_ path: String) -> Bool {
        let p = path.lowercased()
        return p.hasSuffix(".png") || p.hasSuffix(".jpg") || p.hasSuffix(".jpeg") || p.hasSuffix(".heic")
    }

    /// Caps for a single text field coming from someone else's file.
    static let maxTextField = 4_000
    static let maxEntries = 5_000

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    enum Problem: Error, Equatable, CustomStringConvertible {
        case notAUniverse, newer(Int), unsupportedType(String), missing(String), mismatch(String), tooMany

        var description: String {
            switch self {
            case .notAUniverse: return "This isn't a universe file."
            case .newer: return "This universe was made with a newer version of Adventure Together. Update the app to open it."
            case .unsupportedType(let t): return "This is a \(t), which needs a newer version of Adventure Together."
            case .missing(let p): return "Part of this universe is missing (\(p))."
            case .mismatch(let p): return "Part of this universe was changed or damaged (\(p))."
            case .tooMany: return "This universe is too big to open."
            }
        }
    }

    /// Fills in the manifest's file list for `files` (every path but the manifest's own).
    static func list(_ files: [String: Data]) -> [UniverseManifest.FileEntry] {
        files.keys.filter { $0 != manifestPath }.sorted().map { UniverseManifest.FileEntry(path: $0, bytes: files[$0]!.count, sha256: sha256(files[$0]!)) }
    }

    /// The manifest of an unpacked package, after checking its format and that every listed file is there and
    /// unchanged. Files it doesn't list are dropped from `files`, but for a signature: that is made after the manifest.
    static func check(_ files: inout [String: Data]) throws -> UniverseManifest {
        guard let data = files[manifestPath] else { throw Problem.notAUniverse }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // Read the version first, so a newer file is reported as newer rather than as unreadable.
        struct Head: Decodable { var format: String; var formatVersion: Int; var type: String? }
        guard let head = try? decoder.decode(Head.self, from: data), head.format == UniverseManifest.formatName else {
            throw Problem.notAUniverse
        }
        guard head.formatVersion <= UniverseManifest.currentFormat else { throw Problem.newer(head.formatVersion) }
        if let t = head.type, t != UniverseManifest.PackageType.universe.rawValue {
            throw Problem.unsupportedType(t == "module" ? "story module" : "pre-written adventure")
        }
        guard let manifest = try? decoder.decode(UniverseManifest.self, from: migrate(data, from: head.formatVersion)) else {
            throw Problem.notAUniverse
        }
        var kept: [String: Data] = [manifestPath: data]
        for f in manifest.files {
            guard isKnown(f.path) else { continue }
            guard let d = files[f.path] else { throw Problem.missing(f.path) }
            guard d.count == f.bytes, sha256(d) == f.sha256 else { throw Problem.mismatch(f.path) }
            kept[f.path] = d
        }
        kept[OfficialSeal.path] = files[OfficialSeal.path]
        files = kept
        return manifest
    }

    /// The oldest format that can hold these files.
    /// Version 2 added the timeline and plates (a look's line-up, turnaround or building plate).
    static func format(for files: [String: Data]) -> Int {
        files[timelinePath] != nil || files.keys.contains { $0.hasPrefix(artFolder + PlateRules.filePrefix) } ? 2 : 1
    }

    /// Brings an older manifest up to the current format, one version at a time. Version 1 is the first, and its
    /// manifest reads as it is: it has no timeline, so the universe has one time only.
    static func migrate(_ manifest: Data, from version: Int) -> Data {
        manifest
    }

    // MARK: Sealed secrets

    /// What the sealed part holds.
    struct Sealed: Codable {
        var entries: [WorldEntry]
        var bible: String?
        /// Eras' secret changes; not there in a file without any.
        var eras: [UniverseEraSecrets]? = nil
        /// Looks of what the story hadn't shown yet, as words; not there in a file without any.
        var looks: [VisualEntry]? = nil
    }

    /// Seals or unseals the DM's part. This keeps secrets out of sight (a zip viewer shows noise, not spoilers),
    /// not out of reach: the app's code is public, so anyone determined can undo it. The app says so.
    static func seal(_ data: Data, id: UUID) -> Data {
        var out = Data(capacity: data.count)
        var block = 0
        var stream: [UInt8] = []
        for (i, byte) in data.enumerated() {
            if i % 32 == 0 {
                stream = Array(SHA256.hash(data: Data("sealed-\(id.uuidString)-\(block)".utf8)))
                block += 1
            }
            out.append(byte ^ stream[i % 32])
        }
        return out
    }

    static func unseal(_ data: Data, id: UUID) -> Data { seal(data, id: id) }

    /// Text from someone else's file, trimmed to a sane length.
    static func capped(_ s: String, _ limit: Int = maxTextField) -> String {
        s.count > limit ? String(s.prefix(limit)) : s
    }
}
