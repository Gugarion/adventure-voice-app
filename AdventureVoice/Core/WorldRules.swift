import Foundation

/// The rules of the world record (WorldRecord.swift): which shared designs an entry shows by following its
/// links, what each person at the table may see, how the DM's patches are checked and applied, the free checks
/// run after every turn, and turning an old story's lore and visual guide into entries. Plain rules, under test.
enum WorldRules {

    // MARK: Names

    /// A name folded for matching: lower case, no accents, single spaces, no leading "the".
    static func fold(_ s: String) -> String {
        var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if t.hasPrefix("the ") { t.removeFirst(4) }
        return t
    }

    // MARK: Designs by link

    /// A design an entry shows, and where (nil: the design's usual place).
    struct DesignUse: Hashable {
        var design: String
        var on: String?
    }

    /// The shared designs a picture of this entry shows: its own design links first, then those of what it
    /// serves, belongs to or is part of, up to `hops` steps away. The nearest design of each form wins, so a
    /// guard wears their house's uniform rather than the realm's everyday clothing, and only one emblem shows.
    /// `wornBy` gives, for a design, the links it's worn through ("serves": guards and household, not every
    /// member); nil or empty means any link that passes designs. The entry's own design links always count. A link
    /// only some characters know of passes nothing on: a spy's picture never wears their real master's livery.
    static func designs(for id: String, in world: World, hops: Int = 3,
                        wornBy: (String) -> [String]? = { _ in nil }) -> [DesignUse] {
        var out: [DesignUse] = []
        var formsTaken = Set<String>()
        var seen: Set<String> = [id]
        var frontier = [id]
        var via: [String: Set<String>] = [id: []]          // the link kinds on the way to each entry
        for depth in 0...max(0, hops) {
            var next: [String] = []
            for eid in frontier {
                guard let e = world.entry(eid), !e.isRetired else { continue }
                let path = via[eid] ?? []
                for link in e.links where link.rel.isDesign && !link.isPrivate {
                    guard let d = world.entry(link.to), d.kind == .design, !d.isRetired else { continue }
                    if depth > 0, let allowed = wornBy(d.id), !allowed.isEmpty, path.isDisjoint(with: allowed) { continue }
                    let form = SharedDesignRules.Form(d.form).rawValue
                    guard !formsTaken.contains(form) else { continue }
                    formsTaken.insert(form)
                    // A placement belongs to the entry that wrote it; inherited designs go in their usual place.
                    out.append(DesignUse(design: d.id, on: depth == 0 ? link.on : nil))
                }
                for link in e.links where link.rel.passesDesigns && !link.isPrivate && !seen.contains(link.to) {
                    seen.insert(link.to)
                    next.append(link.to)
                    // In worn_by's words: "member of" is "member", "part of" is "part" (it used to keep the whole
                    // name, so a livery worn by members never reached them).
                    via[link.to] = path.union([String(link.rel.rawValue.prefix { $0 != " " })])
                }
            }
            frontier = next
            if frontier.isEmpty { break }
        }
        return out
    }

    // MARK: Who sees what

    /// Who is looking.
    enum Viewer: Hashable {
        /// The DM sees everything, secrets included.
        case dm
        /// A player sees what their character knows.
        case player(character: String)
        /// The host sees what their own character knows, plus any entries they unlocked with Spoilers.
        case host(character: String?, spoilers: Set<String>)
    }

    /// One entry as a viewer sees it.
    struct Seen: Hashable {
        var id: String
        var kind: WorldEntry.Kind
        var name: String
        var text: String
        var secret: String?
        var claim: Bool
        var status: WorldEntry.Status
        var links: [WorldLink]
        var aliases: [String] = []
    }

    /// True when this character knows the entry: common knowledge, on its known-by list, or shown to the whole
    /// table.
    static func knows(_ character: String, _ e: WorldEntry) -> Bool {
        if e.common { return true }
        if e.knownBy.contains(where: { $0.character == character }) { return true }
        return e.tableKnows
    }

    /// What a viewer may see. `openWorld` is the table setting that shows every entry's known text to everyone.
    static func view(_ world: World, for viewer: Viewer, openWorld: Bool = false) -> [Seen] {
        var visible: [Seen] = []
        let ids = Set(world.entries.filter { !$0.isRetired }.map(\.id))
        // `character` nil: the whole table. `all`: the DM, or an entry the host unlocked.
        func seen(_ e: WorldEntry, text: String, character: String? = nil, all: Bool = false) -> Seen {
            let knower = e.knownBy.first { $0.character == character }
            let privateNames = all ? e.knownBy.flatMap { $0.names ?? [] } : knower?.names ?? []
            let links = e.links.filter { l in
                ids.contains(l.to) && (all || !l.isPrivate || character.map { (l.knownBy ?? []).contains($0) } == true)
            }
            return Seen(id: e.id, kind: e.kind, name: e.name, text: text, secret: all ? e.secret : nil,
                        claim: e.tier == .claim, status: all ? e.status : e.status(for: knower),
                        links: links, aliases: e.aliases + privateNames.filter { !e.aliases.contains($0) })
        }
        for e in world.entries where !e.isRetired {
            switch viewer {
            case .dm:
                visible.append(seen(e, text: e.known, all: true))
            case .player(let c):
                if let t = text(of: e, for: c, openWorld: openWorld) { visible.append(seen(e, text: t, character: c)) }
            case .host(let c, let spoilers):
                if spoilers.contains(e.id) {
                    visible.append(seen(e, text: e.known, all: true))
                } else if let c, let t = text(of: e, for: c, openWorld: openWorld) {
                    visible.append(seen(e, text: t, character: c))
                } else if c == nil, isOpen(e, openWorld) || e.common || e.tableKnows {
                    visible.append(seen(e, text: e.known))
                }
            }
        }
        // Links only to what this viewer can see, so a link never names a hidden entry.
        let shown = Set(visible.map(\.id))
        return visible.map { s in var s = s; s.links = s.links.filter { shown.contains($0.to) }; return s }
    }

    /// Shown by the Open world setting. An entry with nothing known for everyone is somebody's alone (a name one
    /// player looked up), so that setting doesn't open it.
    private static func isOpen(_ e: WorldEntry, _ openWorld: Bool) -> Bool { openWorld && !(e.known.isEmpty && !e.knownBy.isEmpty) }

    /// Every name (folded) that a reader who sees `shown` (each name they're given) mustn't come across: those of the
    /// entries they can't see and those only other characters know.
    static func withheldNames(_ world: World, shown: [String]) -> Set<String> {
        let entries = world.entries.filter { $0.kind != .design && !$0.isLookUp }
        return Set(entries.flatMap { [$0.name] + $0.allNames }.map(fold)).subtracting(shown.map(fold)).subtracting([""])
    }

    /// The names the whole table hasn't been told.
    static func untoldNames(_ world: World) -> Set<String> { withheldNames(world, shown: toldNames(world)) }

    /// The names the whole table knows.
    static func toldNames(_ world: World) -> [String] {
        world.entries.filter { $0.kind != .design && ($0.common || $0.tableKnows) }.flatMap { [$0.name] + $0.names }
    }

    /// Whether a longer name ("Crimson Hand sigil") holds one of these.
    static func holds(_ name: String, _ withheld: Set<String>) -> Bool {
        let t = " " + fold(name) + " "
        return withheld.contains { t.contains(" \($0) ") }
    }

    /// Whether a word or phrase gives one of these names away: it is the name, holds it, or is a word of it (unless
    /// it's a word of a `shown` name too).
    static func givesAway(_ term: String, _ withheld: Set<String>, shown: [String] = []) -> Bool {
        let t = " " + fold(term) + " "
        guard t.count > 2, !shown.contains(where: { " \(fold($0)) ".contains(t) }) else { return false }
        return withheld.contains { t.contains(" \($0) ") || " \($0) ".contains(t) }
    }

    /// The entry's text for one character: their own version if they have one, else the known text.
    static func text(of e: WorldEntry, for character: String, openWorld: Bool) -> String? {
        if let mine = e.knownBy.first(where: { $0.character == character }) { return mine.version ?? e.known }
        return knows(character, e) || isOpen(e, openWorld) ? e.known : nil
    }

    // MARK: Patches

    /// A change to one entry: only the fields given change. An unknown id with a name and kind makes a new entry.
    struct Patch: Codable, Hashable {
        var id: String
        var kind: WorldEntry.Kind? = nil
        var name: String? = nil
        var aliases: [String]? = nil
        var known: String? = nil
        var secret: String? = nil
        var common: Bool? = nil
        var revealed: Bool? = nil
        var knownBy: [WorldEntry.Knowing]? = nil
        var addLinks: [WorldLink]? = nil
        var removeLinks: [WorldLink]? = nil
        var status: WorldEntry.Status? = nil
        var look: String? = nil
        var form: String? = nil
        /// Retires the entry (it leaves the DM's digest but is never deleted). A reason is required.
        var retire: String? = nil
        /// The DM confirms a player's claim, which makes it canon.
        var confirm: Bool? = nil
        /// The status everyone outside the known-by list sees. The same as the status: no difference any more.
        var seenStatus: WorldEntry.Status? = nil
    }

    /// Something a patch couldn't do, or a check found. Goes back to the DM as the tool's result.
    struct Issue: Hashable {
        var id: String
        var message: String
    }

    /// The two kinds of kinds: an existing page can move between these, and between no others.
    private static let beings: Set<WorldEntry.Kind> = [.people, .creature]

    /// Applies patches in order. A host ruling (locked entry) can't be changed by the DM; a field can't be
    /// emptied (retire it with a reason instead); links must point at entries that exist; a design's look, once
    /// written, isn't reworded (the DM changes it as a new era instead, as visual guide designs work today).
    /// Statements from a player become claims. `newEra` is for a universe's own eras (Core/UniverseEras.swift), where
    /// time has passed: those may change an entry the host fixed and what a design looks like.
    static func apply(_ patches: [Patch], to world: World, by source: WorldEntry.Source, chapter: Int, newEra: Bool = false)
        -> (world: World, issues: [Issue]) {
        var w = world
        var issues: [Issue] = []
        for p in patches {
            let id = p.id.trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty else { issues.append(Issue(id: "", message: "A patch needs an id.")); continue }
            var e: WorldEntry
            let isNew: Bool
            if let i = w.entries.firstIndex(where: { $0.id == id }) {
                e = w.entries[i]
                isNew = false
                if e.tier == .locked && source != .host && !newEra {
                    issues.append(Issue(id: id, message: "\(e.name) is fixed by the host and can't be changed."))
                    continue
                }
            } else {
                guard let kind = p.kind, let name = p.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
                    issues.append(Issue(id: id, message: "No entry \(id). A new entry needs a kind and a name."))
                    continue
                }
                e = WorldEntry(id: id, kind: kind, name: name, firstChapter: chapter, lastChapter: chapter)
                e.source = source
                isNew = true
            }
            var emptied: [String] = []
            func text(_ new: String?, _ field: String, _ apply: (String) -> Void) {
                guard let new else { return }
                let t = new.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { emptied.append(field) } else { apply(t) }
            }
            text(p.name, "name") { e.name = $0 }
            let writes = !(p.known ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let open = e.tableKnows || e.common, opens = p.revealed == true || p.common == true
            if e.source == .keeper, source != .keeper, (writes && e.known.isEmpty && (open || opens)) || (opens && !open && (writes || !e.known.isEmpty)) {
                // Once the whole table reads the DM's own words, they take the place of the answers players got to their
                // look-ups. Until then each asker keeps the answer they were given, which says nothing new.
                e.knownBy.removeAll { $0.version != nil && ($0.names ?? []).isEmpty }
            }
            text(p.known, "known") { e.known = $0 }
            text(p.secret, "secret") { e.secret = $0 }
            if let look = p.look {
                let t = look.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { emptied.append("look") }
                else if e.kind == .design, let old = e.look, !old.isEmpty, old != t, !isNew, !newEra {
                    issues.append(Issue(id: id, message: "\(e.name)'s look is locked; change it as a new era instead."))
                } else { e.look = t }
            }
            if !emptied.isEmpty {
                issues.append(Issue(id: id, message: "Can't empty \(emptied.joined(separator: ", ")) of \(e.name): retire it with a reason instead."))
            }
            if let a = p.aliases { e.aliases = Array(Set(e.aliases + a.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })).sorted() }
            // A kind of beings can be put right later: an older story's were all taken for peoples, its wolves too.
            if let k = p.kind, k != e.kind {
                if isNew || (Self.beings.contains(k) && Self.beings.contains(e.kind)) { e.kind = k } else {
                    issues.append(Issue(id: id, message: "\(e.name) stays a \(e.kind.rawValue): only people and creature can be changed into each other."))
                }
            }
            if let c = p.common { e.common = c }
            // Shown to the table before anyone had a version of their own: it stays the whole table's.
            if e.tableKnows, !(p.knownBy ?? []).isEmpty { e.audience = .all }
            if let r = p.revealed { e.revealed = r; e.audience = r ? .all : nil }
            if let f = p.form { e.form = f }
            if let s = p.status { e.status = s }
            if let s = p.seenStatus, s != .retired { e.seenStatus = s }
            if e.seenStatus == e.status { e.seenStatus = nil }
            if let kb = p.knownBy {
                for k in kb {
                    if let j = e.knownBy.firstIndex(where: { $0.character == k.character }) {
                        let names = k.names ?? e.knownBy[j].names, status = k.status ?? e.knownBy[j].status
                        e.knownBy[j] = k
                        e.knownBy[j].names = names
                        e.knownBy[j].status = status
                    } else { e.knownBy.append(k) }
                }
            }
            for l in p.removeLinks ?? [] { e.links.removeAll { $0.rel == l.rel && $0.to == l.to } }
            for l in p.addLinks ?? [] {
                guard l.to != id, w.entry(l.to) != nil || patches.contains(where: { $0.id == l.to && $0.name != nil }) else {
                    issues.append(Issue(id: id, message: "Link \(l.rel.rawValue) points at \(l.to), which doesn't exist."))
                    continue
                }
                if l.rel.isDesign, w.entry(l.to)?.kind != .design {
                    issues.append(Issue(id: id, message: "Link \(l.rel.rawValue) points at \(l.to), which isn't a design. Save the design with save_looks first."))
                    continue
                }
                if let j = e.links.firstIndex(where: { $0.rel == l.rel && $0.to == l.to }) {
                    // Sent again with who knows it: that changes. An empty list opens it to everyone.
                    if let who = l.knownBy { e.links[j].knownBy = who.isEmpty ? nil : who }
                } else { e.links.append(l) }
            }
            if let why = p.retire {
                let t = why.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { issues.append(Issue(id: id, message: "Retiring \(e.name) needs a reason.")) }
                else { e.status = .retired; e.retiredBecause = t }
            }
            if source == .player { e.tier = .claim; e.source = .player }
            else if source == .host { e.tier = .locked }
            else if p.confirm == true, e.tier == .claim { e.tier = .canon }
            e.lastChapter = max(e.lastChapter, chapter)
            if isNew { w.entries.append(e) } else if let i = w.entries.firstIndex(where: { $0.id == id }) { w.entries[i] = e }
        }
        return (w, issues)
    }

    // MARK: Free checks (no API call)

    /// Problems in the record itself: two entries answering to the same name, and links to missing entries.
    static func check(_ world: World) -> [Issue] {
        var issues: [Issue] = []
        var owner: [String: String] = [:]
        for e in world.entries where !e.isRetired {
            for n in Set(e.names.map(fold)) {
                if let other = owner[n], other != e.id {
                    issues.append(Issue(id: e.id, message: "\(e.id) and \(other) are both called \"\(n)\"."))
                } else { owner[n] = e.id }
            }
            for l in e.links where world.entry(l.to) == nil {
                issues.append(Issue(id: e.id, message: "\(e.id) links to \(l.to), which doesn't exist."))
            }
        }
        return issues
    }

    /// Dead or gone characters named in a stretch of narration: worth a hidden note to the DM, since it may be
    /// a slip (or a ghost, a memory or a twist, which is the DM's call).
    static func departedNamed(in text: String, world: World) -> [WorldEntry] {
        let t = " " + fold(text) + " "
        return world.entries.filter { e in
            (e.status == .dead || e.status == .gone) && (e.kind == .person || e.kind == .ruler)
                && e.names.contains { mentions(t, fold($0)) }
        }
    }

    /// Entries named in a text (longest names first, whole words only), by names only some characters know too: what
    /// it finds goes to the DM alone.
    static func named(in text: String, world: World) -> [WorldEntry] {
        let t = " " + fold(text) + " "
        return world.entries.filter { e in !e.isRetired && e.allNames.contains { mentions(t, fold($0)) } }
    }

    /// Whether a text says a name, as whole words ("Ash" isn't in "ashes").
    static func says(_ text: String, _ name: String) -> Bool { mentions(" " + fold(text), fold(name)) }

    private static func mentions(_ padded: String, _ name: String) -> Bool {
        guard !name.isEmpty else { return false }
        var from = padded.startIndex
        while let r = padded.range(of: name, range: from..<padded.endIndex) {
            let before = padded[padded.index(before: r.lowerBound)]
            let after = r.upperBound < padded.endIndex ? padded[r.upperBound] : " "
            if !before.isLetter && !before.isNumber && !after.isLetter && !after.isNumber { return true }
            from = r.upperBound
        }
        return false
    }

    // MARK: Designs from the visual guide

    /// A design of the visual guide, as the world record needs it: a design entry with the same id, so world links
    /// (a house flies its banner, a guard wears its livery) can point at it and `designs(for:)` can walk to it.
    struct GuideDesign: Hashable {
        var key: String
        var name: String
        var form: String?
    }

    /// The link a design is shown by, from its form: a building style is built in, clothing is worn, anything
    /// else (an emblem, a pattern) is flown or borne.
    static func designRelation(_ form: String?) -> WorldLink.Relation {
        switch SharedDesignRules.Form(form) {
        case .building: .builtInStyle
        case .clothing: .wears
        default: .flies
        }
    }

    /// Keeps the world record in step with the visual guide's designs: every design gets a design entry (made by
    /// the DM, open to the table, as the guide is) and keeps its form; every entry that both the guide and the
    /// world know links to the designs it shares. It only adds: the storyteller may link a design to an entry with no
    /// look (a house), so a link the guide doesn't have isn't a mistake. What is taken off or deleted goes by name
    /// (`dropDesigns`, `deleteDesign`). Before this, only stories moved over from 1.0 had design entries, so the
    /// hierarchy (kingdom > house > knight) never passed a design on in a new story.
    static func syncDesigns(_ designs: [GuideDesign], uses: [(key: String, shares: [SharedUse])], in world: World) -> World {
        var w = world
        for d in designs {
            if let i = w.entries.firstIndex(where: { $0.id == d.key }) {
                guard w.entries[i].kind == .design else { continue }      // an id clash: leave the other entry alone
                if let f = d.form, w.entries[i].form != f { w.entries[i].form = f }
            } else {
                var e = WorldEntry(id: d.key, kind: .design, name: d.name)
                e.form = d.form
                e.source = .dm
                e.revealed = true
                w.entries.append(e)
            }
        }
        let forms = Dictionary(designs.map { ($0.key, $0.form) }, uniquingKeysWith: { a, _ in a })
        for u in uses where !u.shares.isEmpty {
            guard let i = w.entries.firstIndex(where: { $0.id == u.key }), w.entries[i].kind != .design else { continue }
            for use in u.shares {
                guard let target = w.entry(use.key), target.kind == .design else { continue }
                guard !w.entries[i].links.contains(where: { $0.rel.isDesign && $0.to == use.key }) else { continue }
                w.entries[i].links.append(WorldLink(rel: designRelation(forms[use.key] ?? target.form), to: use.key, on: use.on))
            }
        }
        return w
    }

    /// Designs taken off an entry come off its world entry too: pictures follow the world's links, so one left behind
    /// kept being painted. A link only some characters know of stays: no picture shows it.
    static func dropDesigns(_ designs: Set<String>, from id: String, in world: World) -> World {
        var w = world
        guard let i = w.entries.firstIndex(where: { $0.id == id }) else { return w }
        w.entries[i].links.removeAll { $0.rel.isDesign && !$0.isPrivate && designs.contains($0.to) }
        return w
    }

    /// Puts a design on an entry (a house, a realm), by the link its form asks for.
    static func addDesign(_ design: String, to id: String, in world: World) -> World {
        var w = world
        guard let i = w.entries.firstIndex(where: { $0.id == id }), w.entries[i].kind != .design,
              let d = w.entry(design), d.kind == .design, !showsDesign(design, on: w.entries[i]) else { return w }
        w.entries[i].links.append(WorldLink(rel: designRelation(d.form), to: design))
        return w
    }

    /// Whether an entry itself shows a design, as pictures see it.
    static func showsDesign(_ design: String, on e: WorldEntry) -> Bool {
        e.links.contains { $0.rel.isDesign && !$0.isPrivate && $0.to == design }
    }

    /// A deleted design leaves the world with every link to it. A dead link took the design's place in pictures
    /// (`designs(for:)` gives each form once), so the realm's own emblem never came back.
    static func deleteDesign(_ design: String, in world: World) -> World {
        var w = world
        w.entries.removeAll { $0.id == design && $0.kind == .design }
        for i in w.entries.indices { w.entries[i].links.removeAll { $0.rel.isDesign && $0.to == design } }
        return w
    }

    // MARK: From an old story

    /// Turns an old story's lore glossary and visual guide into entries: visual guide entries keep their key,
    /// kind and look; designs keep their form and become design links; lore terms join the entry of their
    /// visual guide key, or become entries of their own. Everything already in the glossary was shown to the
    /// players, so it's revealed. The prose bible's cast and secrets are left to the 2.0 migration's one-time
    /// DM call, which reads them into patches.
    static func migrate(lore: [LoreEntry], guide: [VisualEntry]) -> World {
        var w = World()
        func kind(_ k: String) -> WorldEntry.Kind {
            switch k.lowercased() {
            case "character": .person
            case "species": .people
            case SharedDesignRules.kind: .design
            default: WorldEntry.Kind(rawValue: k.lowercased()) ?? .place
            }
        }
        for v in guide {
            var e = WorldEntry(id: v.key, kind: kind(v.kind), name: v.name)
            e.look = v.look
            e.form = v.form
            e.picture = v.referenceImage
            if let s = v.species { e.links.append(WorldLink(rel: .memberOf, to: s)) }
            for use in v.shares ?? [] {
                e.links.append(WorldLink(rel: designRelation(guide.first { $0.key == use.key }?.form), to: use.key, on: use.on))
            }
            w.entries.append(e)
        }
        for l in lore {
            if let key = l.key, let i = w.entries.firstIndex(where: { $0.id == key }) {
                w.entries[i].known = l.description
                w.entries[i].aliases = Array(Set(w.entries[i].aliases + (l.aliases ?? []) + (l.term == w.entries[i].name ? [] : [l.term]))).sorted()
                w.entries[i].revealed = true
                if let p = l.picture { w.entries[i].picture = p }
            } else {
                var id = slug(l.term)
                var n = 2
                while w.entry(id) != nil { id = slug(l.term) + "-\(n)"; n += 1 }
                var e = WorldEntry(id: id, kind: .custom, name: l.term, aliases: l.aliases ?? [], known: l.description)
                e.revealed = true
                e.picture = l.picture
                w.entries.append(e)
            }
        }
        return w
    }

    /// A short id from a name: lower case letters and digits joined by dashes.
    static func slug(_ s: String) -> String {
        let parts = fold(s).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let joined = parts.joined(separator: "-")
        return joined.isEmpty ? "entry" : String(joined.prefix(48))
    }
}
