import Foundation

// "Review everything": one pass over the whole visual guide by the stronger reviewing model, with the reference
// pictures, that finds every problem at once instead of one look at a time: wording the painter takes literally
// (with the active painter's own quirks), designs and who wears them, kinds without what makes them recognisable
// or what varies, members that look alike or contradict their kind, changes written into a look instead of the
// timeline, and characters who belong to a people no entry exists for. Each look gets every tip that matters
// (no cap) and one rewrite; Apply all takes every rewrite and new kind in one go, and Undo takes it back. The
// rules are plain, so they're under test; GameSession sends it (LookReviewSession).

enum LookReview {
    /// What each painter gets wrong, for the reviewer. From PC tests (Qwen Image Edit 2511) and the phone and web
    /// painters' known limits.
    static func painterNotes(_ kind: ImageBackendKind) -> String {
        switch kind {
        case .comfyUI:
            return "The painter is Qwen Image Edit on the host's PC. It paints from a reference sheet plus words. It follows long looks well, but colours named anywhere bleed into nearby clothing, counts above three drift, and a kind's marks reach a member's picture only when the kind's must-show words say them (a head-and-shoulders picture of the kind carried neither skin nor ears in tests)."
        case .phone:
            return "The painter is a small model on the phone (FLUX.2 klein). It keeps only the first part of long prompts in mind: keep looks short and concrete, with what matters most first."
        case .web:
            return "The painter is a free web service that sees no reference pictures: every picture is painted from words alone, so each look must say everything that should stay the same."
        case .apple:
            return "The painter is Apple Image Playground: a few short concepts, strict about weapons, blood and real people; long looks are cut."
        case .off:
            return "Pictures are off; review for when they're turned on."
        }
    }

    static let rules = """
    You review the whole visual guide of a story in the Adventure Together app, where an AI DM tells the story and an AI painter draws every picture from these looks. Find every real problem in one pass, so the player can fix everything at once. It's advice: most writing is fine, and the player decides.

    What goes wrong:
    - The painter takes every word literally: personality, history and comparisons can't be painted; an object named for a body part (an antlered crown) grows that part; people written into a place appear in every picture of it; writing (letters, mottos, names) is never painted.
    - A made-up people (species) needs, in its look, how they stand and their size next to a human, and only what every member shares. Its `must_show` must list every mark that makes a member one of them, skin or surface colour included, because a member's own picture gets the kind only from those words. Its `varies` must say what members differ in (hair, build, colouring, height) with ranges, and those traits must stay out of the kind's look, or every member is painted alike. A detail is in the look and must_show, or in varies, never both; having a part can be shared while its colour or shape varies. Its `source` says which established universe or tradition its rules follow (zombies, dwarves and vampires differ between universes); never assume one.
    - A member of a people: their own look holds only what's theirs, never contradicts the kind, and always gives their own pick of each varying trait. Two members whose varying traits match look like twins.
    - A character whose look describes a made-up people with no species entry (pointed ears and blue skin written into each of them) should get a kind: propose it in new_kinds with the members.
    - A look rewritten for a change in the story (now scarred, older, cursed, in new clothes) should be the look as first met, with the change on the timeline instead: say so in a tip.
    - A shared design (sigil, uniform, building style) describes only the design, by shape, colour and material, with at most three of anything. It isn't repeated in the looks of those who wear it. Check who wears what down the hierarchy (a kingdom's colours, a lord's house, the knights who serve it): someone wearing two clashing liveries, a design on someone who shouldn't wear it, or a look that contradicts a design it inherits.
    - Vague looks change from picture to picture; very long ones crowd out the scene. About 15 to 50 concrete words.
    - If a reference picture is attached for an entry, check it against its look: what it shows that the look doesn't say, or the other way round (a different colour, a missing tail, wrong footwear), and say which to change.

    Reply with only this JSON: {"items":[{"key":"...","tips":[{"problem":"...","fix":"..."}],"rewrite":"...","must_show":["..."],"varies":{"trait":"range"}}],"new_kinds":[{"name":"...","look":"...","must_show":["..."],"varies":{"trait":"range"},"members":["key"]}]}
    - Only entries with tips. Each problem and fix is one short plain sentence to the player. Never comment on grammar, spelling or taste.
    - rewrite: the look with every tip applied, keeping the player's meaning and as much of their wording as possible; empty when no rewrite helps. For a kind, must_show and varies when they're missing or wrong (a kind's rewrite leaves varying traits out).
    - new_kinds: only when two or more characters clearly share a made-up people that has no entry.
    """

    struct Item: Hashable {
        var key: String
        var tips: [DescriptionCheck.Tip]
        var rewrite: String?
        var mustShow: [String]?
        var varies: [String: String]?
    }

    struct NewKind: Hashable {
        var name: String
        var look: String
        var mustShow: [String]
        var varies: [String: String]
        var members: [String]
    }

    struct Result: Hashable {
        var items: [Item] = []
        var newKinds: [NewKind] = []
        var isEmpty: Bool { items.isEmpty && newKinds.isEmpty }
        /// How many changes Apply all would make.
        var changes: Int { items.filter { $0.rewrite != nil || $0.mustShow != nil || $0.varies != nil }.count + newKinds.count }
    }

    /// One entry as the reviewer reads it, with its kind's card and the gaps the app already found.
    static func entryText(_ e: VisualEntry, in guide: VisualGuide, picture: Int?, world: World? = nil) -> String {
        var s = "- \(e.key) · \(e.kind == KindRules.kind ? "people/species" : e.kind) · \(e.name): \(e.look.isEmpty ? "(no look yet)" : e.look)"
        if let k = guide.kind(of: e) { s += " | one of \(k.name) (\(k.key))" }
        if let c = e.card {
            if let src = c.source { s += " | source: \(src)" }
            if !c.mustShow.isEmpty { s += " | must show: " + c.mustShow.joined(separator: ", ") }
            if !c.varies.isEmpty { s += " | varies: " + c.varies.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "; ") }
        }
        let designs = guide.designUses(e).map { "\($0.design.name)\($0.on.map { " on \($0)" } ?? "")" }
        if !designs.isEmpty { s += " | wears: " + designs.joined(separator: ", ") }
        // Designs worn through the world record's links (a house's livery on those who serve it).
        if let world, world.entry(e.key) != nil {
            let inherited = WorldRules.designs(for: e.key, in: world, wornBy: { guide.design($0)?.wornBy })
                .compactMap { guide.design($0.design) }.filter { d in d.key != e.key && !(e.shares ?? []).contains { $0.key == d.key } }.map(\.name)
            if !inherited.isEmpty { s += " | wears through who they serve or belong to: " + inherited.joined(separator: ", ") }
        }
        if e.kind == SharedDesignRules.kind, let w = e.wornBy { s += " | worn by: " + w.joined(separator: ", ") }
        let changes = (e.layers ?? []).filter { $0.secret != true }.map { "\($0.label) (\(DossierRules.span($0)))" }
        if !changes.isEmpty { s += " | changes: " + changes.joined(separator: "; ") }
        if let picture { s += " | reference picture \(picture)" }
        return s
    }

    static func request(guide: VisualGuide, painter: ImageBackendKind, pictured: [String], gaps: [LookUpkeep.Gap], world: World? = nil) -> String {
        var parts = ["Painter: " + painterNotes(painter)]
        if !guide.style.isEmpty { parts.append("Art style: " + guide.style) }
        let lines = guide.entries.map { e in entryText(e, in: guide, picture: pictured.firstIndex(of: e.key).map { $0 + 1 }, world: world) }
        parts.append("The visual guide:\n" + lines.joined(separator: "\n"))
        if !gaps.isEmpty { parts.append("The app's own checks found:\n" + gaps.map { "- \($0.message)" }.joined(separator: "\n")) }
        if !pictured.isEmpty { parts.append("Reference pictures are attached in order, numbered from 1.") }
        return parts.joined(separator: "\n\n")
    }

    /// The reviewer's reply, read leniently: what can't be read is left out. Keys not in the guide are dropped.
    static func parse(_ reply: String, guide: VisualGuide) -> Result {
        guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end,
              let json = JSON.parse(String(reply[start...end])) else { return Result() }
        var out = Result()
        for i in json["items"]?.arrayValue ?? [] {
            guard let key = i["key"]?.stringValue?.lowercased(), let e = guide.entry(key) else { continue }
            let tips = (i["tips"]?.arrayValue ?? []).compactMap { t -> DescriptionCheck.Tip? in
                let p = (t["problem"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return p.isEmpty ? nil : DescriptionCheck.Tip(problem: p, fix: (t["fix"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
            }
            guard !tips.isEmpty else { continue }
            var rewrite = (i["rewrite"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if DescriptionCheck.same(rewrite, e.look) { rewrite = "" }
            let isKind = e.kind == KindRules.kind
            out.items.append(Item(key: key, tips: tips, rewrite: rewrite.isEmpty ? nil : rewrite,
                                  mustShow: isKind ? LookTools.strings(i["must_show"]).flatMap { $0.isEmpty ? nil : $0 } : nil,
                                  varies: isKind ? LookTools.sets(i["varies"]) : nil))
        }
        for k in json["new_kinds"]?.arrayValue ?? [] {
            guard let name = k["name"]?.stringValue?.trimmingCharacters(in: .whitespaces), !name.isEmpty,
                  let look = k["look"]?.stringValue, !look.isEmpty else { continue }
            let members = (LookTools.strings(k["members"]) ?? []).map { $0.lowercased() }.filter { guide.entry($0) != nil }
            guard !members.isEmpty, guide.entry(KindRules.key(for: name)) == nil else { continue }
            out.newKinds.append(NewKind(name: name, look: look, mustShow: LookTools.strings(k["must_show"]) ?? [],
                                        varies: LookTools.sets(k["varies"]) ?? [:], members: members))
        }
        return out
    }

    /// The guide with every suggestion taken: rewrites correct the looks as first met,
    /// kinds get their must-show and varying traits, new kinds are added with their members.
    static func applied(_ r: Result, to guide: VisualGuide) -> (guide: VisualGuide, changed: [String]) {
        var g = guide
        var changed: [String] = []
        for item in r.items {
            guard let i = g.entries.firstIndex(where: { $0.key == item.key }) else { continue }
            var e = g.entries[i]
            if let w = item.rewrite { e.write(LookFacts.described(w, of: e), asked: true, also: g.ownKeys(of: e), clock: g.clock) }
            if item.mustShow != nil || item.varies != nil {
                var c = e.card ?? KindCard()
                if let m = item.mustShow { c.mustShow = m }
                if let v = item.varies { c.varies = v }
                e.card = c
            }
            e.settle(since: g.entries[i])
            if e != g.entries[i] { g.entries[i] = e; changed.append(e.key) }
        }
        for k in r.newKinds {
            let key = KindRules.key(for: k.name)
            var kind = VisualEntry(key: key, kind: KindRules.kind, name: k.name, look: k.look)
            var c = KindCard()
            c.mustShow = k.mustShow
            c.varies = k.varies
            kind.card = c
            kind.settle()
            g.entries.append(kind)
            changed.append(key)
            for m in k.members {
                if let i = g.entries.firstIndex(where: { $0.key == m }) { g.entries[i].species = key; changed.append(m) }
            }
        }
        return (g, changed)
    }
}

/// What Apply all changed (Core/LookReview.swift), for Undo: the entries before and as applied. Undo puts an
/// entry back only while it is still exactly as applied; a new kind Apply all added is removed the same way.
struct ReviewUndo: Equatable {
    var before: [VisualEntry]
    var after: [VisualEntry]
    /// The repaint offers from before, and the peoples whose sheets the host had painted again since.
    var offers: [RepaintOffer] = []
    var repainted: Set<String> = []

    func undone(_ guide: VisualGuide) -> (guide: VisualGuide, restored: [String], skipped: Int) {
        var g = guide
        var restored: [String] = [], skipped = 0
        for a in after {
            guard let i = g.entries.firstIndex(where: { $0.key == a.key }), g.entries[i] == a else { skipped += 1; continue }
            if let b = before.first(where: { $0.key == a.key }) { g.entries[i] = b } else { g.entries.remove(at: i) }
            restored.append(a.key)
        }
        return (g, restored, skipped)
    }
}
