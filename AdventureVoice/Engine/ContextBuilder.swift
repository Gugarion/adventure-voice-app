import Foundation

/// Builds what the DM reads each turn from budgets, so the stored world can grow without limit while each
/// request stays capped. The frozen part (rules, universe digest, story notes, world digest, world index,
/// recaps and the last scene of the previous chapter) is made once at chapter start and cached; entries named
/// during the chapter that aren't in the digest are appended later as hidden notes (recall), which keeps the
/// cached history untouched; standing context such as the table rules goes once at the end of each request
/// instead of riding every message in the history. Token counts are estimates (charsPerToken), measured on
/// real stories at about 2.2 to 2.5 characters a token, rules and tool calls included.
/// Spike: nothing in the app calls this yet; the 2.0 rework puts it behind the DM provider port.
struct ContextBuilder {

    struct Budget: Hashable {
        var rules = 15_000
        var universe = 6_000
        var notes = 3_000
        var digest = 12_000
        var index = 6_000
        var recaps = 5_000
        /// The chapter's own conversation: past `wrapUp` the DM is asked to steer toward a chapter end, past
        /// `mustEnd` to end it this turn, and at `hardStop` the app closes it (raised from 185k: current models
        /// take 1M, so a long scene is never cut off mid-turn, while cost per turn still argues for wrapping up).
        var wrapUp = 140_000
        var mustEnd = 170_000
        var hardStop = 300_000
    }

    static let charsPerToken = 2.3

    static func tokens(_ s: String) -> Int { Int((Double(s.count) / charsPerToken).rounded(.up)) }

    struct Recap: Hashable {
        var chapter: Int
        var text: String
        /// One line for older chapters.
        var line: String
    }

    struct Input {
        var rules: String
        var universe: String? = nil
        var notes: String = ""
        var world: World
        /// The player characters' entry ids: always in the digest.
        var party: [String] = []
        /// Where the party is: entries linked to it (one step) go in the digest.
        var place: String? = nil
        var chapter: Int
        var recaps: [Recap] = []
        /// The previous chapter's last DM turns, word for word, so a new chapter picks up mid-scene.
        var lastScene: String? = nil
    }

    enum Part: String, CaseIterable { case rules, universe, notes, digest, index, recaps }

    struct Block: Hashable {
        var part: Part
        var text: String
        var tokens: Int
    }

    struct Plan {
        var blocks: [Block]
        var digest: [String]
        var index: [String]
        /// Entries left out of both (findable with look_up).
        var left: [String]
        var tokens: Int { blocks.reduce(0) { $0 + $1.tokens } }
        func tokens(_ part: Part) -> Int { blocks.filter { $0.part == part }.reduce(0) { $0 + $1.tokens } }
    }

    var budget = Budget()

    // MARK: The frozen part

    func plan(_ input: Input) -> Plan {
        var blocks: [Block] = []
        func add(_ part: Part, _ text: String) {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { blocks.append(Block(part: part, text: t, tokens: Self.tokens(t))) }
        }
        add(.rules, input.rules)                                   // never trimmed
        if let u = input.universe { add(.universe, Self.clip(u, budget.universe)) }
        add(.notes, Self.clip(input.notes, budget.notes))

        let ranked = rank(input)
        var digest: [String] = [], index: [String] = [], left: [String] = []
        var digestText: [String] = [], indexText: [String] = []
        let digestHead = "# World (full entries)", indexHead = "# World index (look_up for more)"
        // Each entry is counted with its line break, after the heading, so the joined block stays in budget.
        var used = Self.tokens(digestHead), usedIndex = Self.tokens(indexHead)
        let must = Set(input.party)
        for e in ranked {
            let full = Self.entryText(e, in: input.world)
            let t = Self.tokens(full + "\n")
            if must.contains(e.id) || used + t <= budget.digest {
                digest.append(e.id); digestText.append(full); used += t
                continue
            }
            let line = Self.indexLine(e)
            let lt = Self.tokens(line + "\n")
            if usedIndex + lt <= budget.index {
                index.append(e.id); indexText.append(line); usedIndex += lt
            } else {
                left.append(e.id)
            }
        }
        if !digestText.isEmpty { add(.digest, digestHead + "\n" + digestText.joined(separator: "\n")) }
        if !indexText.isEmpty { add(.index, indexHead + "\n" + indexText.joined(separator: "\n")) }
        add(.recaps, recapText(input))
        return Plan(blocks: blocks, digest: digest, index: index, left: left)
    }

    /// Entries in the order they earn a place in the digest: player characters, host rulings, open threads,
    /// what's linked to where the party is, what the last two chapters touched, then the rest by how recently
    /// they came up. Retired entries are left out (look_up still finds them).
    func rank(_ input: Input) -> [WorldEntry] {
        let w = input.world
        let party = Set(input.party)
        var near = Set<String>()
        if let p = input.place, let place = w.entry(p) {
            near.insert(p)
            place.links.forEach { near.insert($0.to) }
            w.entries.filter { $0.links.contains { $0.to == p } }.forEach { near.insert($0.id) }
        }
        func score(_ e: WorldEntry) -> Int {
            if party.contains(e.id) { return 0 }
            if e.tier == .locked { return 1 }
            if e.kind == .thread && e.status == .active { return 2 }
            if near.contains(e.id) { return 3 }
            if e.lastChapter >= input.chapter - 2 { return 4 }
            return 5
        }
        return w.entries.filter { !$0.isRetired }
            .enumerated()
            .sorted { a, b in
                let (sa, sb) = (score(a.element), score(b.element))
                if sa != sb { return sa < sb }
                if a.element.lastChapter != b.element.lastChapter { return a.element.lastChapter > b.element.lastChapter }
                return a.offset < b.offset
            }
            .map(\.element)
    }

    /// An entry as the DM reads it in full.
    static func entryText(_ e: WorldEntry, in w: World) -> String {
        var s = "- \(e.id) · \(e.kind.rawValue) · \(e.name)"
        if !e.aliases.isEmpty { s += " (also \(e.aliases.joined(separator: ", ")))" }
        if e.status != .active { s += " [\(e.status.rawValue)]" }
        if e.tier == .claim { s += " [player's claim, unconfirmed]" }
        if e.tier == .locked { s += " [fixed by the host]" }
        if !e.known.isEmpty { s += ": " + e.known }
        if let secret = e.secret, !secret.isEmpty { s += " SECRET: " + secret }
        if !e.links.isEmpty {
            s += " Links: " + e.links.map { "\($0.rel.rawValue) \(w.entry($0.to)?.name ?? $0.to)" }.joined(separator: "; ") + "."
        }
        if e.common { s += " Common knowledge." }
        if !e.knownBy.isEmpty {
            s += " Known by: " + e.knownBy.map { k in k.version.map { "\(k.character) (believes: \($0))" } ?? k.character }
                .joined(separator: ", ") + "."
        } else if !e.revealed && !e.common {
            s += " Not yet revealed."
        }
        if let look = e.look, e.kind == .design { s += " Look: " + look }
        return s
    }

    /// An entry in one line for the index.
    static func indexLine(_ e: WorldEntry) -> String {
        let hook = e.known.split(separator: " ").prefix(8).joined(separator: " ")
        return "- \(e.id) · \(e.kind.rawValue) · \(e.name)" + (hook.isEmpty ? "" : ": \(hook)")
    }

    /// The last three chapters' recaps in full, older ones a line each, newest kept first when over budget,
    /// then the previous chapter's last scene.
    func recapText(_ input: Input) -> String {
        let sorted = input.recaps.sorted { $0.chapter > $1.chapter }
        var parts: [String] = []
        var used = 0
        if let scene = input.lastScene?.trimmingCharacters(in: .whitespacesAndNewlines), !scene.isEmpty {
            let t = "# Where the last chapter stopped\n" + Self.clip(scene, budget.recaps / 2)
            parts.append(t); used += Self.tokens(t)
        }
        var recapLines: [String] = []
        for (i, r) in sorted.enumerated() {
            let t = i < 3 ? "Chapter \(r.chapter): \(r.text)" : "Chapter \(r.chapter): \(r.line)"
            let n = Self.tokens(t)
            if used + n > budget.recaps { break }
            recapLines.append(t); used += n
        }
        if !recapLines.isEmpty { parts.insert("# Chapters so far\n" + recapLines.reversed().joined(separator: "\n"), at: 0) }
        return parts.joined(separator: "\n\n")
    }

    /// Text cut to a token budget at a sentence or word end.
    static func clip(_ s: String, _ tokens: Int) -> String {
        let limit = Int(Double(tokens) * charsPerToken)
        guard s.count > limit else { return s }
        let cut = String(s.prefix(limit))
        if let r = cut.range(of: ". ", options: .backwards), cut.distance(from: cut.startIndex, to: r.lowerBound) > limit / 2 {
            return String(cut[..<r.upperBound]).trimmingCharacters(in: .whitespaces)
        }
        return cut.split(separator: " ").dropLast().joined(separator: " ")
    }

    // MARK: During the chapter

    /// Entries named in the latest player message or narration that the DM doesn't have in full yet, as one
    /// hidden note to append. `already` holds what's in the digest or was recalled earlier this chapter.
    func recall(_ text: String, world: World, already: Set<String>) -> (ids: [String], note: String?) {
        let found = WorldRules.named(in: text, world: world).filter { !already.contains($0.id) }
        guard !found.isEmpty else { return ([], nil) }
        let body = found.map { Self.entryText($0, in: world) }.joined(separator: "\n")
        return (found.map(\.id), "[[world]] Entries named just now:\n" + body)
    }

    /// Standing context for one request: placed once, last, and not kept in the history. Today the table rules
    /// note rides every message, about 20k tokens per 100 turns.
    static func standing(_ notes: [String]) -> String? {
        let t = notes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return t.isEmpty ? nil : t.joined(separator: "\n\n")
    }

    enum ChapterState: Equatable { case ok, wrapUp, mustEnd, full }

    /// How full the chapter's conversation is, from the size the last request reported.
    func chapterState(conversationTokens used: Int) -> ChapterState {
        if used >= budget.hardStop { return .full }
        if used >= budget.mustEnd { return .mustEnd }
        if used >= budget.wrapUp { return .wrapUp }
        return .ok
    }
}
