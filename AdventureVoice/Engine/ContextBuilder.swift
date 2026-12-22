import Foundation

/// Builds what the DM reads each turn from budgets, so the stored world can grow without limit while each
/// request stays capped. The frozen part (rules, a rules pack, universe digest, story notes, world digest, world
/// index and the last scene of the previous chapter) is made once at chapter start and cached; entries
/// named during the chapter that aren't in the digest are appended later as hidden notes (recall), which keeps
/// the cached history untouched; standing context such as the table rules goes once with each turn instead of
/// riding every message in the history (DMRequest.standing). Token counts are estimates (charsPerToken),
/// measured on real stories at about 2.2 to 2.5 characters a token, rules and tool calls included.
/// The game session uses it for every DM turn: the world part of the frozen instructions (`frozenWorld`), the
/// recall note with each move, the standing block, what of the saved history is sent (`history`) and the
/// chapter's limits (`chapterState`). The story's own rules, framework and bible stay as they were
/// (DMInstructions.story), so their cached copy is unchanged.
struct ContextBuilder {

    struct Budget: Hashable {
        var rules = 15_000
        var universe = 6_000
        var notes = 3_000
        var digest = 12_000
        var index = 6_000
        /// The previous chapter's last turns, word for word.
        var lastScene = 2_500
        /// Kept for a rules pack (a game system's rules the DM plays by). No pack exists yet: the slot is empty.
        var rulesPack = 1_500
        /// Full entries recalled with one move, at most: the rest come with a later move, when named again.
        var recall = 2_000
        /// The chapter's own conversation: past `wrapUp` the DM is asked to steer toward a chapter end, past
        /// `mustEnd` to end it this turn, and at `hardStop` the app closes it (raised from 185k: current models
        /// take 1M, so a long scene is never cut off mid-turn, while cost per turn still argues for wrapping up).
        var wrapUp = 140_000
        var mustEnd = 170_000
        var hardStop = 300_000
    }

    static let charsPerToken = 2.3

    static func tokens(_ s: String) -> Int { Int((Double(s.count) / charsPerToken).rounded(.up)) }

    struct Input {
        var rules: String
        /// A rules pack, clipped to its budget. Nil until there is such a thing.
        var rulesPack: String? = nil
        var universe: String? = nil
        var notes: String = ""
        var world: World
        /// The player characters' entry ids: always in the digest.
        var party: [String] = []
        /// Where the party is: entries linked to it (one step) go in the digest.
        var place: String? = nil
        var chapter: Int
        /// The previous chapter's last DM turns, word for word and oldest first, so a new chapter picks up where it stopped.
        var lastScene: [String] = []
    }

    enum Part: String, CaseIterable { case rules, rulesPack, universe, notes, digest, index, lastScene }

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
        if let pack = input.rulesPack { add(.rulesPack, Self.clip(pack, budget.rulesPack)) }
        if let u = input.universe { add(.universe, Self.clip(u, budget.universe)) }
        add(.notes, Self.clip(input.notes, budget.notes))

        let ranked = rank(input)
        var digest: [String] = [], index: [String] = [], left: [String] = []
        var digestText: [String] = [], indexText: [String] = []
        let digestHead = Self.digestHead, indexHead = Self.indexHead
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
        add(.lastScene, lastSceneText(input.lastScene))
        return Plan(blocks: blocks, digest: digest, index: index, left: left)
    }

    static let digestHead = "# World (full entries, as of the start of this chapter; change it with update_world)"
    /// The DM has no look-up tool: an entry listed here comes in full with the move after it is named.
    static let indexHead = "# World index (one line each; the full entry comes when it is named in play)"

    /// The world part of a chapter's frozen instructions: the rules pack slot, then the world digest and index
    /// within budget, then where the last chapter stopped. Empty for a first chapter with no world entries and no pack.
    /// The player characters (`party`, entry ids) always go in full.
    func frozenWorld(_ world: World, party: [String], place: String? = nil, chapter: Int,
                     lastScene: [String] = [], rulesPack: String? = nil) -> String {
        let p = plan(Input(rules: "", rulesPack: rulesPack, world: world, party: party.filter { world.entry($0) != nil },
                           place: place, chapter: chapter, lastScene: lastScene))
        return p.blocks.map(\.text).joined(separator: "\n\n")
    }

    /// The entries a chapter's frozen world text holds in full (as opposed to a line in the index). It reads the
    /// text itself, so it also works for a chapter frozen by an older build ("- id (flags): ..." lines).
    static func fullEntries(in frozen: String, world: World) -> Set<String> {
        let full = frozen.components(separatedBy: "\n" + indexHead).first ?? frozen
        let lines = Set(full.split(separator: "\n").map(String.init))
        return Set(world.entries.map(\.id).filter { id in
            lines.contains { $0.hasPrefix("- \(id) ·") || $0.hasPrefix("- \(id) (") }
        })
    }

    /// Entries recalled earlier in the chapter: the ids in the [[world]] notes kept in its history.
    static func recalled(in messages: [DMMessage]) -> Set<String> {
        var ids = Set<String>()
        for m in messages where m.role == .table {
            for t in m.texts where t.hasPrefix(recallTag) {
                for line in t.split(separator: "\n") where line.hasPrefix("- ") {
                    if let id = line.dropFirst(2).components(separatedBy: " · ").first { ids.insert(id) }
                }
            }
        }
        return ids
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
        if let others = e.seenStatus { s += " [\(e.status.rawValue); those not in Known by think: \(others.rawValue)]" }
        else if e.status != .active { s += " [\(e.status.rawValue)]" }
        if e.tier == .claim { s += " [player's claim, unconfirmed]" }
        if e.tier == .locked { s += " [fixed by the host]" }
        if !e.known.isEmpty { s += ": " + e.known }
        if let secret = e.secret, !secret.isEmpty { s += " SECRET: " + secret }
        if !e.links.isEmpty {
            s += " Links: " + e.links.map { l in
                "\(l.rel.rawValue) \(w.entry(l.to)?.name ?? l.to)" + (l.isPrivate ? " (only \((l.knownBy ?? []).joined(separator: ", ")) know)" : "")
            }.joined(separator: "; ") + "."
        }
        if e.common { s += " Common knowledge." }
        if !e.knownBy.isEmpty {
            s += e.tableKnows ? " The whole table knows it. Known by: " : " Known by: "
            s += e.knownBy.map { k in
                let own = [k.version.map { "believes: \($0)" },
                           (k.names ?? []).isEmpty ? nil : "alone knows the name \((k.names ?? []).joined(separator: ", "))",
                           k.version != nil && e.status(for: k) != e.status ? "thinks it is \(e.status(for: k).rawValue)" : nil].compactMap { $0 }
                return k.character + (own.isEmpty ? "" : " (\(own.joined(separator: "; ")))")
            }.joined(separator: ", ") + "."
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

    static let lastSceneHead = "# Where the last chapter stopped (its last turns, word for word: after the short \"Previously...\" recap, carry on from here; don't retell them in full)"

    /// The previous chapter's last turns within budget, or "" when there are none. The end matters most: earlier
    /// turns are left out first, and a last turn too long by itself loses its beginning.
    func lastSceneText(_ turns: [String]) -> String {
        let told = turns.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let last = told.last else { return "" }
        let room = budget.lastScene - Self.tokens(Self.lastSceneHead + "\n")
        var kept = Self.clipStart(last, room)
        for t in told.dropLast().reversed() {
            let more = t + "\n\n" + kept
            if Self.tokens(more) > room { break }
            kept = more
        }
        return Self.lastSceneHead + "\n" + kept
    }

    /// The end of a text that fits a token budget, from the start of a sentence or word.
    static func clipStart(_ s: String, _ tokens: Int) -> String {
        let limit = Int(Double(tokens) * charsPerToken)
        guard s.count > limit else { return s }
        let cut = String(s.suffix(limit))
        if let r = cut.range(of: ". "), cut.distance(from: cut.startIndex, to: r.upperBound) < limit / 2 {
            return String(cut[r.upperBound...])
        }
        guard let space = cut.firstIndex(where: \.isWhitespace) else { return cut }     // a language without spaces
        let rest = cut[space...].trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? cut : rest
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

    static let recallTag = "[[world]]"
    static let recallHead = recallTag + " Entries named just now:"

    /// Entries named in the latest player message or the recent narration that the DM doesn't have in full yet,
    /// as one hidden note that goes (and is kept) with the move. `texts` come in order of importance (the
    /// player's words first): within the recall budget, entries named earlier in that order win; an entry that
    /// doesn't fit comes with a later move, when it is named again. `already` holds what's in the frozen digest
    /// or was recalled earlier this chapter.
    func recall(_ texts: [String], world: World, already: Set<String>) -> (ids: [String], note: String?) {
        var seen = already
        var found: [WorldEntry] = []
        for t in texts {
            for e in WorldRules.named(in: t, world: world) where !seen.contains(e.id) {
                seen.insert(e.id)
                found.append(e)
            }
        }
        var ids: [String] = [], lines: [String] = []
        var used = Self.tokens(Self.recallHead + "\n")
        for e in found {
            var line = Self.entryText(e, in: world)
            var t = Self.tokens(line + "\n")
            if used + t > budget.recall {
                // A single entry longer than the whole budget still comes, cut at a sentence; others wait.
                guard ids.isEmpty else { continue }
                line = Self.clip(line, budget.recall - used - 1)
                t = Self.tokens(line + "\n")
            }
            ids.append(e.id); lines.append(line); used += t
        }
        guard !ids.isEmpty else { return ([], nil) }
        return (ids, Self.recallHead + "\n" + lines.joined(separator: "\n"))
    }

    func recall(_ text: String, world: World, already: Set<String>) -> (ids: [String], note: String?) {
        recall([text], world: world, already: already)
    }

    /// Standing context for one turn: one block, sent with the turn and never kept in the history
    /// (DMRequest.standing). The table rules note used to ride every message, about 20k tokens per 100 turns.
    static func standing(_ notes: [String]) -> String? {
        let t = notes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return t.isEmpty ? nil : t.joined(separator: "\n\n")
    }

    /// The saved history as it goes to the DM. Builds before this one kept the table rules note in every message;
    /// the standing block carries the rules now, so those copies are left out instead of being sent again. The
    /// saved chapter itself is not rewritten (restore points fingerprint its messages), and the screen already
    /// hides the notes.
    static func history(_ messages: [DMMessage]) -> [DMMessage] {
        messages.map { m in
            let kept = m.parts.filter { !isStandingNote($0) }
            return m.role == .table && !kept.isEmpty && kept.count < m.parts.count ? DMMessage(m.role, kept) : m
        }
    }

    private static func isStandingNote(_ part: DMPart) -> Bool {
        if case .text(let t) = part { return TableRules.isNote(t) }
        return false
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
