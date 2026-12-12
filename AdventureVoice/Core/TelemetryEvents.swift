import Foundation

// Anonymous usage stats: what host options people pick, how long pictures, DM replies and voices take, and what
// fails. Nothing here can carry story text, a name or an ID: every field is one of a fixed list of values, times are
// bands rather than seconds, and dates are whole days. host/stats/schema.json is the same list for the collector
// (TelemetryEventsTests checks the two match), and the collector refuses anything outside it.

/// The kinds of thing that are counted.
enum StatsEvent: String, Codable, CaseIterable, CodingKeyRepresentable {
    case tableSettings      // the host's table options, at most once a week
    case picture            // a picture finished or failed
    case dmTurn             // a DM reply finished or failed
    case voice              // a voice was downloaded or loaded
    case feature            // a feature was used
}

/// How something ended. Error messages are never sent, only one of these.
enum StatsOutcome: String, Codable, CaseIterable {
    case ok, cancelled, timeout, unreachable, overloaded, rateLimited, network, keyRejected, outOfMemory, failed
}

enum StatsPictureKind: String, Codable, CaseIterable { case scene, sheet, face, design, place, other }
enum StatsPictureBackend: String, Codable, CaseIterable { case pc, onPhone, apple, web, none }

extension ImageBackendKind {
    /// How the anonymous stats name it.
    var stats: StatsPictureBackend {
        switch self {
        case .phone: return .onPhone
        case .apple: return .apple
        case .web: return .web
        case .comfyUI: return .pc
        case .off: return .none
        }
    }
}

/// The family of the picture model, never its file name (a custom workflow's name could say anything).
enum StatsPictureModel: String, Codable, CaseIterable {
    case qwenImageEdit, flux2Klein, apple, custom, other

    static func from(_ name: String) -> StatsPictureModel {
        let n = name.lowercased()
        if n.contains("qwen") { return .qwenImageEdit }
        if n.contains("klein") || n.contains("flux") { return .flux2Klein }
        if n.contains("apple") || n.contains("playground") { return .apple }
        return n.isEmpty ? .other : .custom
    }
}

/// The family of the DM's model, never its full id.
enum StatsDMModel: String, Codable, CaseIterable {
    case opus, sonnet, haiku, fable, otherClaude, other

    static func from(_ id: String) -> StatsDMModel {
        let n = id.lowercased()
        for family in [StatsDMModel.opus, .sonnet, .haiku, .fable] where n.contains(family.rawValue) { return family }
        return n.contains("claude") ? .otherClaude : .other
    }
}

enum StatsPlayStyle: String, Codable, CaseIterable { case live, ownTime, mixed }

/// The World record's host settings (rework step 9). The values are the ones its design names; when the
/// setting lands, its own cases replace these strings.
enum StatsLoreReview: String, Codable, CaseIterable { case off, list, auto }
enum StatsDesignCards: String, Codable, CaseIterable { case onRequest, auto, off }

enum StatsFeature: String, Codable, CaseIterable {
    case redoPicture, fixDetail, rewind, storySoFar, fateCheck, reviewLore, linkJoin, listenCancelled, narrationSkipped, codex
}

/// Numbers turned into bands, so no single phone stands out.
enum StatsBands {
    static let time = ["0-5s", "5-10s", "10-20s", "20-40s", "40-80s", "80-160s", "160s+"]
    static let players = ["1", "2-3", "4-5", "6+"]
    static let steps = ["1-4", "5-8", "9-20", "21+", "unknown"]
    static let length = ["short", "medium", "long"]
    static let retries = ["0", "1", "2+"]
    static let voteLimit = ["none", "under1h", "1-6h", "6-24h", "over24h"]
    static let size = ["small", "standard", "large"]
    static let effort = ["low", "medium", "high", "xhigh", "max", "other"]
    static let onOff = ["on", "off"]

    static func time(_ seconds: Double) -> String {
        let edges: [Double] = [5, 10, 20, 40, 80, 160]
        return time[edges.firstIndex { seconds < $0 } ?? edges.count]
    }

    static func players(_ n: Int) -> String { n <= 1 ? "1" : n <= 3 ? "2-3" : n <= 5 ? "4-5" : "6+" }
    /// A picture's steps; nil when the painter doesn't say (a custom PC workflow, the web service, Apple).
    static func steps(_ n: Int?) -> String {
        guard let n else { return "unknown" }
        return n <= 4 ? "1-4" : n <= 8 ? "5-8" : n <= 20 ? "9-20" : "21+"
    }
    /// A DM reply's length in characters.
    static func length(_ characters: Int) -> String { characters < 600 ? "short" : characters < 1500 ? "medium" : "long" }
    static func retries(_ n: Int) -> String { n <= 0 ? "0" : n == 1 ? "1" : "2+" }

    /// A vote's time limit in hours; nil when there is none.
    static func voteLimit(hours: Double?) -> String {
        guard let h = hours, h > 0 else { return "none" }
        return h < 1 ? "under1h" : h < 6 ? "1-6h" : h <= 24 ? "6-24h" : "over24h"
    }

    /// A picture's size by its pixel count: up to about 0.6 megapixels, up to 1.2, or more.
    static func size(width: Int, height: Int) -> String {
        let pixels = width * height
        return pixels <= 600_000 ? "small" : pixels <= 1_200_000 ? "standard" : "large"
    }

    static func effort(_ e: String) -> String { effort.contains(e) ? e : "other" }
    static func onOff(_ on: Bool) -> String { on ? "on" : "off" }
}

/// Every field each event may carry, and every value it may take.
enum StatsSchema {
    static func values<E: RawRepresentable & CaseIterable>(_ e: E.Type) -> [String] where E.RawValue == String {
        e.allCases.map(\.rawValue)
    }

    static let fields: [StatsEvent: [String: [String]]] = [
        .tableSettings: [
            "players": StatsBands.players,
            "playStyle": values(StatsPlayStyle.self),
            "voteLimit": StatsBands.voteLimit,
            "loreReview": values(StatsLoreReview.self),
            "designCards": values(StatsDesignCards.self),
            "autoPictures": StatsBands.onOff,
            "pictureBackend": values(StatsPictureBackend.self),
            "pcPreset": ["qwenEdit", "custom"],          // ComfyPreset, which lives with the iPhone settings
            "autoSheets": StatsBands.onOff,
            "narrator": values(TTSEngine.self),
            "characterVoices": values(TTSEngine.self),
            "handsFree": StatsBands.onOff,
            "sendMode": ["now", "hold", "review"],       // HeardSendMode, likewise
            "readOptions": StatsBands.onOff,
            "dmModel": values(StatsDMModel.self),
            "effort": StatsBands.effort,
            "fastMode": StatsBands.onOff,
            "hosting": values(HostingChoice.self),
        ],
        .picture: [
            "kind": values(StatsPictureKind.self),
            "backend": values(StatsPictureBackend.self),
            "model": values(StatsPictureModel.self),
            "size": StatsBands.size,
            "steps": StatsBands.steps,
            "wait": StatsBands.time,
            "paint": StatsBands.time,
            "outcome": values(StatsOutcome.self),
            "redo": StatsBands.onOff,
        ],
        .dmTurn: [
            "model": values(StatsDMModel.self),
            "effort": StatsBands.effort,
            "firstWords": StatsBands.time,
            "total": StatsBands.time,
            "length": StatsBands.length,
            "retries": StatsBands.retries,
            "outcome": values(StatsOutcome.self),
        ],
        .voice: [
            "engine": values(TTSEngine.self),
            "ready": StatsBands.time,
            "outcome": values(StatsOutcome.self),
        ],
        .feature: [
            "name": values(StatsFeature.self),
        ],
    ]

    static let platforms = ["ios", "ipados", "macos", "android", "windows", "linux", "web"]
    static let tiers = ["runsWell", "runsSlowly", "notOnThisDevice", "needsTrial", "unknown"]

    /// The list as the collector reads it (host/stats/schema.json), with keys sorted so the file never churns.
    static func json() -> Data {
        struct File: Encodable {
            let version = 1
            let events: [String: [String: [String]]]
            let platforms: [String]
            let tiers: [String]
        }
        let events = Dictionary(uniqueKeysWithValues: fields.map { ($0.key.rawValue, $0.value) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(File(events: events, platforms: platforms, tiers: tiers))) ?? Data()
    }
}

/// One counted thing: an event and its fields.
struct StatsRecord: Codable, Hashable {
    let event: StatsEvent
    let fields: [String: String]

    /// Every field the event needs is there, and every value is one of its list.
    var isValid: Bool {
        guard let allowed = StatsSchema.fields[event], Set(fields.keys) == Set(allowed.keys) else { return false }
        return fields.allSatisfy { allowed[$0.key]?.contains($0.value) == true }
    }

    /// The same record always gives the same key, so counts add up.
    var key: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    init(event: StatsEvent, fields: [String: String]) {
        self.event = event
        self.fields = fields
    }

    init?(key: String) {
        guard let r = try? JSONDecoder().decode(StatsRecord.self, from: Data(key.utf8)) else { return nil }
        self = r
    }

    static func picture(kind: StatsPictureKind, backend: StatsPictureBackend, model: StatsPictureModel,
                        width: Int, height: Int, steps: Int?, waitSeconds: Double, paintSeconds: Double,
                        outcome: StatsOutcome, redo: Bool) -> StatsRecord {
        StatsRecord(event: .picture, fields: [
            "kind": kind.rawValue, "backend": backend.rawValue, "model": model.rawValue,
            "size": StatsBands.size(width: width, height: height), "steps": StatsBands.steps(steps),
            "wait": StatsBands.time(waitSeconds), "paint": StatsBands.time(paintSeconds),
            "outcome": outcome.rawValue, "redo": StatsBands.onOff(redo),
        ])
    }

    static func dmTurn(model: String, effort: String, firstWordsSeconds: Double, totalSeconds: Double,
                       characters: Int, retries: Int, outcome: StatsOutcome) -> StatsRecord {
        StatsRecord(event: .dmTurn, fields: [
            "model": StatsDMModel.from(model).rawValue, "effort": StatsBands.effort(effort),
            "firstWords": StatsBands.time(firstWordsSeconds), "total": StatsBands.time(totalSeconds),
            "length": StatsBands.length(characters), "retries": StatsBands.retries(retries),
            "outcome": outcome.rawValue,
        ])
    }

    static func voice(engine: TTSEngine, readySeconds: Double, outcome: StatsOutcome) -> StatsRecord {
        StatsRecord(event: .voice, fields: [
            "engine": engine.rawValue, "ready": StatsBands.time(readySeconds), "outcome": outcome.rawValue,
        ])
    }

    static func feature(_ f: StatsFeature) -> StatsRecord {
        StatsRecord(event: .feature, fields: ["name": f.rawValue])
    }

    /// The host's table options. The caller passes the settings' own raw values; anything unknown fails `isValid`
    /// and is simply not counted.
    struct TableSettings {
        var players = 1
        var playStyle = StatsPlayStyle.live
        var voteLimitHours: Double? = nil
        var loreReview = StatsLoreReview.list
        var designCards = StatsDesignCards.onRequest
        var autoPictures = true
        var pictureBackend = StatsPictureBackend.pc
        var pcPreset = "qwenEdit"
        var autoSheets = true
        var narrator = TTSEngine.apple
        var characterVoices = TTSEngine.apple
        var handsFree = false
        var sendMode = "hold"
        var readOptions = true
        var dmModel = ""
        var effort = "medium"
        var fastMode = false
        var hosting = HostingChoice.iRunIt
    }

    static func tableSettings(_ s: TableSettings) -> StatsRecord {
        StatsRecord(event: .tableSettings, fields: [
            "players": StatsBands.players(s.players), "playStyle": s.playStyle.rawValue,
            "voteLimit": StatsBands.voteLimit(hours: s.voteLimitHours), "loreReview": s.loreReview.rawValue,
            "designCards": s.designCards.rawValue, "autoPictures": StatsBands.onOff(s.autoPictures),
            "pictureBackend": s.pictureBackend.rawValue, "pcPreset": s.pcPreset,
            "autoSheets": StatsBands.onOff(s.autoSheets), "narrator": s.narrator.rawValue,
            "characterVoices": s.characterVoices.rawValue, "handsFree": StatsBands.onOff(s.handsFree),
            "sendMode": s.sendMode, "readOptions": StatsBands.onOff(s.readOptions),
            "dmModel": StatsDMModel.from(s.dmModel).rawValue, "effort": StatsBands.effort(s.effort),
            "fastMode": StatsBands.onOff(s.fastMode), "hosting": s.hosting.rawValue,
        ])
    }
}

/// What every batch says about where it came from, coarsely: the app's version, the platform, the OS's major
/// version and how well the phone makes pictures itself. No model name, no region, no language.
struct StatsHeader: Codable, Hashable {
    var app: String
    var build: String
    var platform: String
    var os: String
    var tier: String

    init(app: String, build: String, platform: String, osVersion: String, tier: CapabilityVerdict?) {
        self.app = app
        self.build = build
        self.platform = platform
        os = String(osVersion.split(separator: ".").first ?? "")
        self.tier = tier?.rawValue ?? "unknown"
    }

    var isValid: Bool {
        Self.matches(app, #"^[0-9]{1,3}(\.[0-9]{1,3}){0,2}$"#) && Self.matches(build, #"^[0-9]{1,6}$"#)
            && Self.matches(os, #"^[0-9]{1,3}$"#)
            && StatsSchema.platforms.contains(platform) && StatsSchema.tiers.contains(tier)
    }

    static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }
}

/// One day's counts from one phone, as sent. `nonce` is random for every batch and means nothing beyond it: it
/// only lets the collector skip a batch that arrives twice because an answer was lost.
struct StatsBatch: Codable, Hashable {
    struct Count: Codable, Hashable {
        var e: StatsEvent
        var f: [String: String]
        var n: Int
    }

    var v = 1
    var nonce: String
    var day: String
    var header: StatsHeader
    var counts: [Count]

    static let maxCounts = 2000
    static let maxCount = 100_000

    var isValid: Bool {
        StatsDay.date(day) != nil && header.isValid && !counts.isEmpty && counts.count <= Self.maxCounts
            && Self.matches(nonce)
            && counts.allSatisfy { (1...Self.maxCount).contains($0.n) && StatsRecord(event: $0.e, fields: $0.f).isValid }
    }

    static func matches(_ nonce: String) -> Bool { StatsHeader.matches(nonce, #"^[0-9a-f]{32}$"#) }

    static func newNonce() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}

/// Whole days in UTC, written 2026-12-07, the same everywhere in the world.
enum StatsDay {
    static func calendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        return cal
    }

    static func key(_ date: Date) -> String {
        let c = calendar().dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, key.count == 10 else { return nil }
        let d = calendar().date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        return d.flatMap { Self.key($0) == key ? $0 : nil }
    }

    /// Whole days from `a` to `b` (negative when `b` is earlier); nil when either isn't a day.
    static func between(_ a: String, _ b: String) -> Int? {
        guard let da = date(a), let db = date(b) else { return nil }
        return calendar().dateComponents([.day], from: da, to: db).day
    }
}
