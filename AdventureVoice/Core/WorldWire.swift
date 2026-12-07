import Foundation

/// One world entry as a joined phone may see it. Built on the host's phone from WorldRules.view, so it carries
/// only what that reader may know: never a secret, another character's version or known-by list, the tier or
/// source, a design's look, the host's Spoilers unlocks, or an entry the reader can't see at all.
/// Kind, relation and status travel as plain words, so a phone on a build with fewer of them still reads the rest.
struct WorldCard: Codable, Hashable, Identifiable {
    var id: String
    var kind: String
    var name: String
    var aliases: [String]? = nil
    /// The reader's own version when their character has one, otherwise what the players have learned.
    var text: String
    /// Links whose target this reader can also see.
    var links: [Link]? = nil
    /// active, dead or gone.
    var status: String = Status.active.rawValue
    /// A player's statement the story hasn't confirmed yet.
    var claim: Bool? = nil
    /// A painted picture of it (file in the host's art folder), when there is one.
    var picture: String? = nil
    /// Changes whenever anything above changes, so the host sends only entries that changed.
    var rev: Int = 0

    struct Link: Codable, Hashable {
        var rel: String
        var to: String
    }

    enum Status: String, Codable, CaseIterable { case active, dead, gone }

    var entryKind: WorldEntry.Kind { WorldEntry.Kind(rawValue: kind) ?? .custom }
    var isClaim: Bool { claim == true }

    /// Every name the story uses for it, longest first (for linking names in the story text).
    var names: [String] {
        ([name] + (aliases ?? [])).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 3 }.sorted { $0.count > $1.count }
    }
}

/// The world as it travels: every card the first time (and always over iCloud, where readers may miss versions),
/// afterwards only the cards that changed and the ids that went.
struct WorldUpdate: Codable, Hashable {
    var full: Bool
    var cards: [WorldCard]
    var removed: [String]? = nil
}

/// Names in the story text that open an entry (its id), longest first.
struct NameLink: Hashable {
    var id: String
    var names: [String]
}

enum WorldWire {
    /// Who a set of cards is for.
    enum Reader: Hashable {
        /// A player: what their character knows (by the character's id, see characterID).
        case player(character: String)
        /// What the whole table knows: common knowledge and entries the story showed to everyone. A shared
        /// screen (the display role) and the table copy over iCloud, which every phone can read, get this.
        case table
    }

    /// The id a character goes by in known-by lists: its visual guide key, or else its name as a slug. Nil when
    /// the player has no character yet (they then read what the whole table knows).
    static func characterID(key: String, name: String) -> String? {
        let k = key.trimmingCharacters(in: .whitespaces).lowercased()
        if !k.isEmpty { return k }
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? nil : WorldRules.slug(n)
    }

    static func reader(for player: PartyPlayer?) -> Reader {
        guard let p = player, let c = characterID(key: p.characterKey, name: p.character) else { return .table }
        return .player(character: c)
    }

    /// The cards one reader may see. `pictures` adds a reference picture by entry id (the visual guide's) for an
    /// entry with no painted picture of its own.
    static func cards(_ world: World, for reader: Reader, openWorld: Bool, pictures: [String: String] = [:]) -> [WorldCard] {
        let viewer: WorldRules.Viewer
        switch reader {
        case .player(let c): viewer = .player(character: c)
        case .table: viewer = .host(character: nil, spoilers: [])
        }
        // Designs are looks, kept with the visual guide: no card, and no link to one.
        let seen = WorldRules.view(world, for: viewer, openWorld: openWorld).filter { $0.kind != .design }
        let shown = Set(seen.map(\.id))
        return seen.compactMap { s in
            guard let e = world.entry(s.id) else { return nil }
            var c = WorldCard(id: s.id, kind: s.kind.rawValue, name: s.name,
                              aliases: e.aliases.isEmpty ? nil : e.aliases, text: s.text)
            let links = s.links.filter { shown.contains($0.to) }.map { Link(rel: $0.rel.rawValue, to: $0.to) }
            c.links = links.isEmpty ? nil : links
            c.status = (s.status == .dead ? Status.dead : s.status == .gone ? Status.gone : Status.active).rawValue
            c.claim = s.claim ? true : nil
            c.picture = e.picture ?? pictures[e.id]
            c.rev = revision(of: c)
            return c
        }
    }

    typealias Link = WorldCard.Link
    typealias Status = WorldCard.Status

    /// A fingerprint of everything a card shows (FNV-1a), the same on every phone and every run.
    static func revision(of c: WorldCard) -> Int {
        var parts = [c.id, c.kind, c.name, (c.aliases ?? []).joined(separator: "\u{1F}"), c.text, c.status,
                     c.isClaim ? "claim" : "", c.picture ?? ""]
        parts += (c.links ?? []).map { "\($0.rel)>\($0.to)" }
        var h: UInt64 = 0xcbf29ce484222325
        for b in parts.joined(separator: "\u{1E}").utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return Int(truncatingIfNeeded: h & 0x7fff_ffff_ffff_ffff)
    }

    /// What to send a phone that already has `sent` (id -> rev), and what it has afterwards. Nil `sent` means
    /// the phone has nothing yet: everything goes, marked full. Nil update: nothing changed.
    static func update(_ cards: [WorldCard], since sent: [String: Int]?) -> (update: WorldUpdate?, sent: [String: Int]) {
        let now = Dictionary(cards.map { ($0.id, $0.rev) }, uniquingKeysWith: { a, _ in a })
        guard let sent else { return (WorldUpdate(full: true, cards: cards), now) }
        let changed = cards.filter { sent[$0.id] != $0.rev }
        let removed = sent.keys.filter { now[$0] == nil }.sorted()
        guard !changed.isEmpty || !removed.isEmpty else { return (nil, now) }
        return (WorldUpdate(full: false, cards: changed, removed: removed.isEmpty ? nil : removed), now)
    }

    /// A phone's cards after an update from the host.
    static func merge(_ u: WorldUpdate, into have: [WorldCard]) -> [WorldCard] {
        if u.full { return u.cards }
        let gone = Set(u.removed ?? []).union(u.cards.map(\.id))
        return have.filter { !gone.contains($0.id) } + u.cards
    }

    /// The names to link in story text, for the cards a reader has.
    static func nameLinks(_ cards: [WorldCard]) -> [NameLink] {
        cards.map { NameLink(id: $0.id, names: $0.names) }.filter { !$0.names.isEmpty }
    }

    // MARK: What the DM reads

    /// The DM's view of the world as plain lines, for the system prompt at the start of a chapter: every entry
    /// with its secret, who knows it and its links. About `limit` characters at most: past that, entries are listed
    /// by id and name only, and past twice that only counted. Nil when the world is empty (an old story with no
    /// entries reads exactly as before).
    static func digest(_ world: World, limit: Int = 9_000) -> String? {
        let live = world.entries.filter { !$0.isRetired }
        guard !live.isEmpty else { return nil }
        var out = "# World (as of the start of this chapter; change it with update_world)\n"
        var short: [String] = []
        var shortLength = 0
        var left = 0
        for e in live {
            let line = digestLine(e)
            let brief = "\(e.id): \(e.name)"
            if short.isEmpty && left == 0 && out.count + line.count <= limit { out += line + "\n" }
            else if out.count + shortLength + brief.count + 2 <= limit * 2 { short.append(brief); shortLength += brief.count + 2 }
            else { left += 1 }
        }
        if !short.isEmpty { out += "More entries (id: name): " + short.joined(separator: "; ") + "\n" }
        if left > 0 { out += "(\(left) more entries not listed.)\n" }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func digestLine(_ e: WorldEntry) -> String {
        var flags = [e.kind.rawValue]
        if e.status != .active { flags.append(e.status.rawValue) }
        if e.tier == .locked { flags.append("fixed by the host") }
        if e.tier == .claim { flags.append("player's claim, unconfirmed") }
        flags.append(e.common ? "common knowledge" : e.revealed ? "shown to the table" : "hidden from players")
        var s = "- \(e.id) (\(flags.joined(separator: ", "))): \(e.name)"
        if !e.aliases.isEmpty { s += " [also: \(e.aliases.joined(separator: ", "))]" }
        s += "."
        if !e.known.isEmpty { s += " \(e.known)" }
        if let secret = e.secret, !secret.isEmpty { s += " Secret: \(secret)" }
        if !e.knownBy.isEmpty {
            s += " Known by: " + e.knownBy.map { k in k.version.map { "\(k.character) (believes: \($0))" } ?? k.character }
                .joined(separator: ", ") + "."
        }
        if !e.links.isEmpty { s += " Links: " + e.links.map { "\($0.rel.rawValue) \($0.to)" }.joined(separator: ", ") + "." }
        return s
    }
}
