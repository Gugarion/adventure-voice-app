import Foundation

/// What the visual guide is missing or has let slip, found without asking anyone: the DM gets these back with
/// every save_looks result and, while any remain, in its context each turn, so dossiers, kinds and the clock
/// are kept up to date as the story goes rather than only when someone notices. Plain rules, so under test.
enum LookUpkeep {
    struct Gap: Equatable {
        var key: String
        var message: String
    }

    static func gaps(guide: VisualGuide, now: StoryMoment, limit: Int = 8) -> [Gap] {
        var out: [Gap] = []
        let kinds = guide.entries.filter { $0.kind == KindRules.kind }
        for k in kinds {
            let card = k.card
            if card?.source == nil {
                out.append(Gap(key: k.key, message: "\(k.name) (\(k.key)) has no `source`: which established universe or tradition its rules follow, or 'new'. Ask whoever decides if the story hasn't made it clear; never assume."))
            }
            if (card?.mustShow ?? []).isEmpty {
                out.append(Gap(key: k.key, message: "\(k.name) has no `must_show`: the traits every member shows in every picture."))
            }
            if (card?.varies ?? [:]).isEmpty {
                out.append(Gap(key: k.key, message: "\(k.name) has no `varies`: what members differ in (hair, build, colouring) and the range, so they don't all look alike."))
            }
            let members = guide.entries.filter { $0.species == k.key && $0.key != k.key }
            for m in members {
                let missing = DossierRules.missingVariety(own: m.anchorTraits, card: card)
                if !missing.isEmpty {
                    out.append(Gap(key: m.key, message: "\(m.name) (one of the \(k.name)) has no own \(missing.joined(separator: " or ")): give them their own pick within the kind's range with save_looks."))
                }
            }
            for (a, b) in DossierRules.lookAlikes(members.map { ($0.key, $0.anchorTraits) }, card: card) {
                let na = guide.entry(a)?.name ?? a, nb = guide.entry(b)?.name ?? b
                out.append(Gap(key: b, message: "\(na) and \(nb) look the same in what the \(k.name) differ in: make them distinct."))
            }
            for q in card?.openQuestions ?? [] {
                let who = q.asks.map { "ask \($0), whose creation it is" } ?? "ask the host"
                out.append(Gap(key: k.key, message: "Open about the \(k.name): \(q.question) (\(who), in [brackets], when it matters)."))
            }
        }
        for e in guide.entries {
            for l in DossierRules.overdue(e.layers ?? [], at: now) {
                out.append(Gap(key: e.key, message: "\(e.name)'s \(l.label) (\(l.id)) was due to lead to \(l.leadsTo ?? "something") by now: end it, make it lasting, or update it with change_look."))
            }
            if e.born != nil, guide.clock?.year(in: now.chapter) == nil {
                out.append(Gap(key: e.key, message: "\(e.name) has a `born` year but the story has no year yet: set_clock."))
            }
        }
        return Array(out.prefix(limit))
    }

    /// Kinds whose shared look mentions what members differ in. That's right when it only says they have it ("frilled
    /// crests") and wrong when it gives everyone the same ("silver hair"), which only reading it can tell: so it's for
    /// the host's Looks check, never for the storyteller, who can't change a locked look and would tell the table.
    static func sharedVariety(guide: VisualGuide) -> [Gap] {
        guide.entries.filter { $0.kind == KindRules.kind }.compactMap { k in
            let words = Set(k.look.lowercased().split { !$0.isLetter }.map(String.init))
            let named = DossierRules.varyingKeys(k.card).filter { key in
                let one = key.hasSuffix("s") ? String(key.dropLast()) : key
                return words.contains(key) || words.contains(one) || words.contains(one + "s")
            }
            guard !named.isEmpty else { return nil }
            return Gap(key: k.key, message: "\(k.name)'s look mentions \(named.joined(separator: " and ")), which members differ in. If it gives all of them the same, suggest a look without that; if it only says they have it, leave it.")
        }
    }

    /// The gaps for the DM, as one note. It comes with every request until they are filled, so it says itself that
    /// a question is asked once.
    static func note(_ gaps: [Gap]) -> String {
        "Still to fill in the visual guide (do it now when the story allows, never in the narration): " + gaps.map(\.message).joined(separator: " ")
            + " " + askOnce
    }

    static let askOnce = "This list comes back every turn; a question on it is asked once. If you have asked it before, don't ask again: leave it open and tell the story without settling it."

    static let lookTag = "[[looks now]]"

    /// What the DM sees of the visual guide every request (in the standing block, never saved): the looks of
    /// who and what is in the latest scenes as they are now, with the changes in effect and how each ends, one
    /// line for anyone else with a change in effect, the other keys, and the gaps. The DM never saw saved looks
    /// before, so it rewrote them from memory and they drifted. Capped near `maxChars` (about 1.3k tokens).
    static func standing(guide: VisualGuide, now: StoryMoment, focus: [String], maxChars: Int = 3_000) -> String? {
        guard !guide.entries.isEmpty else { return nil }
        var lines = [lookTag + " The visual guide as saved, at \(now.label.lowercased()). Narrate to match it; change it only with save_looks (add, correct) or change_look (a change in the story)."]
        var used = lines[0].count
        var shown = Set<String>()
        func line(_ e: VisualEntry, full: Bool) -> String {
            let r = guide.resolved(e, at: now)
            var s = "- \(e.key) · " + DossierRules.dmLine(name: e.name, kindName: guide.kind(of: e)?.name, resolved: r,
                                                          layers: e.layers ?? [], at: now)
            if full { s += ": " + DossierRules.pictureText(r, designs: []) }
            return s
        }
        for key in focus where !shown.contains(key) {
            guard let e = guide.entry(key) else { continue }
            let l = line(e, full: true)
            if used + l.count > maxChars { break }
            lines.append(l); used += l.count; shown.insert(key)
        }
        for e in guide.entries where !shown.contains(e.key) && (e.layers ?? []).contains(where: { $0.applies(at: now) }) {
            let l = line(e, full: false)
            if used + l.count > maxChars { break }
            lines.append(l); used += l.count; shown.insert(e.key)
        }
        let rest = guide.entries.filter { !shown.contains($0.key) }.map(\.key)
        if !rest.isEmpty {
            let l = "Also saved: " + rest.joined(separator: ", ") + "."
            if used + l.count <= maxChars + 600 { lines.append(l); used += l.count }
        }
        if let views = PlateRules.viewDigest(guide.entries) { lines.append(views) }
        let g = gaps(guide: guide, now: now, limit: 5)
        if !g.isEmpty { lines.append(note(g)) }
        return lines.joined(separator: "\n")
    }

    /// For a story begun before dossiers (or with gaps since): what the DM is asked to bring up to date in one
    /// go, or nil when nothing is missing. Prose looks become named traits, looks restated whole at a chapter
    /// become real changes, peoples get their cards, the story gets its year.
    static func backfillNote(guide: VisualGuide, now: StoryMoment) -> String? {
        var asks: [String] = []
        let prose = guide.entries.filter { ($0.kind == "character") && ($0.traits ?? []).isEmpty && !$0.look.isEmpty }.map(\.key)
        if !prose.isEmpty {
            asks.append("Send these characters again with save_looks, their look as first met split into `traits` (same words, nothing new): \(prose.joined(separator: ", ")).")
        }
        let restated = guide.entries.flatMap { e in (e.layers ?? []).filter { $0.paint == .restated }.map { "\(e.key) (\($0.id), from \($0.start.label.lowercased()))" } }
        if !restated.isEmpty {
            asks.append("These looks were rewritten whole at a chapter, before changes could be recorded: \(restated.joined(separator: "; ")). For each, record what really changed with change_look (an injury, new clothes, ageing; on_top or swap, from that chapter and how long it lasts), then end the rewritten look by its id.")
        }
        if guide.clock == nil {
            asks.append("If the story has an in-world year, set_clock and give the main characters a `born` year. If any character belongs to a made-up people or species without a `species` entry, add it with its card.")
        }
        let g = gaps(guide: guide, now: now, limit: 12)
        guard !asks.isEmpty || !g.isEmpty else { return nil }
        return "Bring the visual guide up to date with the dossier rules, without changing anything the players have seen: "
            + (asks + g.map(\.message)).joined(separator: " ") + " Keep every look's meaning; ask in [brackets] only what someone else must decide."
    }
}
