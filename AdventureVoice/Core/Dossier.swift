import Foundation

// Character dossiers: who someone is when the story first meets them, and every change after that as a layer
// on a timeline. The app works out how anyone looks at any chapter and turn from these, so a three-turn spell,
// a disguise, an infection that gets worse and then leaves a scar, or forty years passing are each written
// once and never copied into a new whole look. Places and vehicles use the same layers (a burned castle, a
// refitted ship). Plain rules, so they're under test.

/// A point in the story: a chapter and a DM turn within it (0 = the chapter's start).
struct StoryMoment: Codable, Hashable, Comparable {
    var chapter: Int
    var turn: Int = 0

    static func < (a: StoryMoment, b: StoryMoment) -> Bool {
        a.chapter != b.chapter ? a.chapter < b.chapter : a.turn < b.turn
    }

    /// "Chapter 3, turn 5", or "Chapter 3" at its start.
    var label: String { turn <= 0 ? "Chapter \(chapter)" : "Chapter \(chapter), turn \(turn)" }
}

/// One named part of a look ("eyes": "green eyes"). Named parts are what let a change swap a trait instead of
/// adding a second, contradicting one next to it.
struct LookTrait: Codable, Hashable {
    var key: String
    var text: String
    /// Who said it. Nil: the story.
    var by: LookBy? = nil
}

/// Who a line of a look comes from. The player's word beats the story's, and both beat what the app filled in.
/// `unconfirmed` is an age from a shared file, or one that turned up later: it doesn't count until the player confirms it.
enum LookBy: String, Codable, Hashable { case player, story, app, unconfirmed }

/// One change on someone's timeline.
struct LookLayer: Codable, Hashable, Identifiable {
    var id: String
    var label: String
    var type: Kind = .other
    var start: StoryMoment
    /// When it stops (the moment it no longer applies). Nil while it lasts.
    var end: StoryMoment? = nil
    var lasts: Lasting = .temporary
    /// For `until`: the condition that ends it ("until the curse is lifted").
    var until: String? = nil
    var paint: Paint = .onTop
    /// What it adds (on top), or the whole new body (replace).
    var text: String? = nil
    /// For `swap`: the traits it changes, by key.
    var sets: [String: String]? = nil
    /// For `replace`: the anchor traits that survive ("eyes").
    var keeps: [String]? = nil
    /// For an on-top change while another layer replaces the body ("a stiff, bound left wing"). Nil: hidden then.
    var inOtherForms: String? = nil
    /// Characters who see through it (an illusion). The table and its pictures see the layer.
    var seenThroughBy: [String]? = nil
    /// What it becomes if nothing is done, and by when (a badly set arm heals crooked).
    var leadsTo: String? = nil
    var leadsBy: StoryMoment? = nil
    /// How they speak while it lasts ("none", "fragments", "slurred") and a voice override (a VoiceProfile key).
    var speech: String? = nil
    var voice: String? = nil
    /// The shared designs (house livery, sigils) stop showing while it lasts (a festival gown, a prisoner's rags).
    var dropsDesigns: Bool? = nil
    /// Its own reference sheet (file in the story's art folder), for a replaced body or swapped visible traits.
    var sheet: String? = nil
    /// Decided by the DM and not shown to the table until the story reveals it.
    var secret: Bool? = nil
    /// The shared designs shown from this layer on, when it changes them (a new livery). Nil: unchanged.
    var shares: [SharedUse]? = nil
    /// True when the change is part of the world as it stands (set while building the world, in session zero),
    /// not something begun in play: a world export keeps these and leaves story changes out. Everything else on
    /// a dossier (the anchor, kind cards, designs, places, the calendar) is the world's.
    var world: Bool? = nil

    enum Kind: String, Codable, CaseIterable {
        case injury, illness, ageing, outfit, disguise, spell, curse, transformation, form, mark, growth, other

        var label: String {
            switch self {
            case .injury: "Injury"
            case .illness: "Illness or infection"
            case .ageing: "Ageing"
            case .outfit: "Outfit"
            case .disguise: "Disguise"
            case .spell: "Spell"
            case .curse: "Curse"
            case .transformation: "Transformation"
            case .form: "Other form"
            case .mark: "Mark or scar"
            case .growth: "Growth"
            case .other: "Other change"
            }
        }
    }

    enum Lasting: String, Codable, CaseIterable {
        case temporary, until, progressing, permanent

        var label: String {
            switch self {
            case .temporary: "Temporary"
            case .until: "Until something happens"
            case .progressing: "Getting worse or better"
            case .permanent: "Permanent"
            }
        }
    }

    /// How a change shows in a picture.
    enum Paint: String, Codable, CaseIterable {
        /// Added over the look: a sling, bandages, glowing runes, a new cloak.
        case onTop
        /// Some named traits become others: amber eyes, white hair.
        case swap
        /// A whole new body that keeps only the named traits: a raven, a wolf, an illusion of someone else.
        case replace

        var label: String {
            switch self {
            case .onTop: "On top of the look"
            case .swap: "Changes some traits"
            case .replace: "A whole new body"
            }
        }
    }

    func applies(at m: StoryMoment) -> Bool { start <= m && (end.map { m < $0 } ?? true) }
}

/// What a people, species or creature kind is, beyond its look: which story's canon it follows, what every
/// member shows, how they age and change, and what narration needs to know. Questions nobody has settled stay
/// listed instead of being guessed.
struct KindCard: Codable, Hashable {
    /// "5e SRD 5.2.1", "Tolkien's Middle-earth", "Original". The DM follows that canon where the card is silent.
    var source: String? = nil
    /// Traits every member shows, painted into every member's sheet (members are painted from words).
    var mustShow: [String] = []
    /// What members differ in, by trait, with the range ("hair": "black, deep auburn, ash-blond or silver; cropped
    /// to waist-long"). Members' sheets take these from their own look, and unnamed members in a scene are each
    /// painted different within them. Without it every member of a people came out with the same hair and
    /// colouring.
    var varies: [String: String] = [:]
    var lifespan: String? = nil
    /// The age life stages count from, in years. Nil: they don't age by years (or nobody knows).
    var stages: [LifeStage] = []
    /// Ready-made bodies members can take (a wolf at spring tide), each a replace layer when used.
    var forms: [KindForm] = []
    /// Rules narration needs, by name ("speed": "slow on land, fast in water").
    var rules: [String: String] = [:]
    var questions: [KindQuestion] = []
    /// How members speak and sound by default ("deep voices"; "breathy groans, no words").
    var speech: String? = nil
    /// What the app took out of the shared words because it varies, oldest first (VisualEntry.settle).
    var moved: [Moved]? = nil
    /// `player` once the host has saved the card: the app never changes its words by itself then.
    var by: LookBy? = nil

    /// Whether what every member shows was ever written: a list that emptied because its items vary was.
    var hasMarks: Bool { !mustShow.isEmpty || (moved ?? []).contains { $0.from == .mustShow } }

    /// Whether what members differ in was ever written: a range that emptied because they all have the same was.
    var hasVaries: Bool { !varies.isEmpty || (moved ?? []).contains { $0.from == .varies } }

    /// Whether the host said that every member has the same of this, under any name for the trait.
    func isShared(_ aspect: KindSplit.Aspect, of trait: String) -> Bool {
        (moved ?? []).contains { $0.from == .varies && $0.aspect == aspect && KindSplit.samePart($0.trait, trait) }
    }

    /// The card with what the host typed, theirs from now on. Nil: nothing is left on it.
    func setByHost(source: String?, mustShow: [String], varies: [String: String]) -> KindCard? {
        var c = self
        c.source = source
        c.mustShow = mustShow
        c.varies = varies
        var said = c
        said.moved = nil
        said.by = nil
        guard said != KindCard() else { return nil }
        c.by = .player
        return c
    }

    /// Words that were shared and now vary, with what is needed to put them back.
    struct Moved: Codable, Hashable {
        /// The key in `varies`.
        var trait: String
        /// What every member had, only the words taken out and their part ("curled horns", "slender body").
        var was: String
        /// The words that were taken out, and what they speak of.
        var words: [String]
        var aspect: KindSplit.Aspect
        var from: Source
        /// The whole look or must-show item before, and after (nil: the item went whole).
        var full: String
        var left: String? = nil
        /// The range before the words were added to it, and with them (nil: it had them already).
        var rangeBefore: String? = nil
        var rangeAfter: String? = nil

        /// `varies` is the other way round: a range that lost what every member has. `full` and `left` are the ranges.
        enum Source: String, Codable { case look, mustShow, varies }
    }

    struct LifeStage: Codable, Hashable {
        var fromAge: Int
        var label: String? = nil
        var sets: [String: String] = [:]
    }

    struct KindForm: Codable, Hashable {
        var name: String
        var text: String
        var keeps: [String] = []
        var trigger: String? = nil
    }

    /// Something the source doesn't settle. Answered by the host, a player (things that player controls), or
    /// the DM; the DM's answer can stay secret until the story shows it.
    struct KindQuestion: Codable, Hashable {
        var question: String
        var answer: String? = nil
        var by: Decider? = nil
        var secret: Bool? = nil
        /// The player who decides it, when it's theirs (a spell they made, a rule they control).
        var asks: String? = nil
    }

    enum Decider: String, Codable { case host, player, dm }

    /// Questions still open: nobody has answered and nobody has handed them to the DM.
    var openQuestions: [KindQuestion] { questions.filter { $0.answer == nil && $0.by != .dm } }
}

/// The story's in-world calendar: the year (or years since the start) in each chapter, set when time jumps.
struct StoryClock: Codable, Hashable {
    /// Chapter -> year. A chapter not listed keeps the year of the last listed chapter before it.
    var years: [String: Int] = [:]

    func year(in chapter: Int) -> Int? {
        let known = years.compactMap { k, v in Int(k).map { ($0, v) } }.filter { $0.0 <= chapter }
        return known.max { $0.0 < $1.0 }?.1
    }

    mutating func set(_ year: Int, from chapter: Int) { years[String(chapter)] = year }
}

/// How someone looks at one moment, worked out from their anchor, kind and layers.
struct ResolvedLook: Hashable {
    /// The look's words, without the kind's (they're added by whoever paints it) and without designs.
    var look: String
    /// On-top changes, each a short phrase, after the designs.
    var onTop: [String] = []
    /// The layer that replaced the body, if any: its traits kept, and whether the kind still applies (it doesn't).
    var replacedBy: String? = nil
    var keeps: [String] = []
    /// Designs show unless the body was replaced or a layer took them off.
    var showsDesigns = true
    /// The reference sheet to paint from: a layer's own (by layer id), or nil for the anchor's.
    var sheetLayer: String? = nil
    var speech: String? = nil
    var voice: String? = nil
    var age: Int? = nil
    /// The chest trait in effect, which the look's words leave out. Nil once a layer replaced the body.
    var chest: LookTrait? = nil
    /// The lines the look is made of, before any on-top change. Empty once a layer replaced the body.
    var traits: [LookTrait] = []
    /// Labels of the layers in effect, for the DM's line and the timeline.
    var layers: [String] = []
}

enum DossierRules {
    /// The trait keys every being's look is split into, in the order they're written.
    static let beingKeys = ["being", "age", "gender", "height", "weight", "build", "fitness", "skin", "face", "eyes", "hair", "marks", "clothing", "footwear", "carried"]

    /// Traits in a fixed order (known keys first, then any others as written), joined into one look. The chest is
    /// left out: only a known adult's own sheet says it (VisualGuide.pictureLook).
    static func text(_ traits: [LookTrait]) -> String {
        let order = beingKeys
        let sorted = traits.filter { $0.key != "chest" }.enumerated().sorted { a, b in
            let ia = order.firstIndex(of: a.element.key) ?? order.count + a.offset
            let ib = order.firstIndex(of: b.element.key) ?? order.count + b.offset
            return ia < ib
        }.map(\.element)
        return sorted.map { sentence(named($0)) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Parts whose words always say what they are ("young woman", "a white surcoat").
    private static let selfNamed: Set<String> = ["age", "gender", "height", "build", "face", "marks", "clothing", "footwear", "carried", "look"]

    /// A trait's words, with the part named when they don't say it: an eyes trait of only "dark blue" became
    /// a sentence of its own ("Dark blue.") and the painter gave her dark blue hair (build 57). It's "Eyes: dark
    /// blue" now.
    static func named(_ t: LookTrait) -> String {
        let text = t.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = t.key.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !key.isEmpty, !selfNamed.contains(key.lowercased()) else { return text }
        let words = text.lowercased()
        let stems = key.lowercased().split(separator: " ").map { $0.count > 3 && $0.hasSuffix("s") ? String($0.dropLast()) : String($0) }
        return stems.contains(where: { words.contains($0) }) ? text : "\(key): \(text)"
    }

    /// Traits with some replaced by key; keys not there yet are added.
    static func swapped(_ traits: [LookTrait], _ sets: [String: String]) -> [LookTrait] {
        var out = traits.map { t in sets[t.key].map { LookTrait(key: t.key, text: $0) } ?? t }
        for (k, v) in sets.sorted(by: { $0.key < $1.key }) where !traits.contains(where: { $0.key == k }) {
            out.append(LookTrait(key: k, text: v))
        }
        return out.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Age in years at a chapter: the clock's year minus the year they were born.
    static func age(born: Int?, clock: StoryClock?, chapter: Int) -> Int? {
        guard let born, let year = clock?.year(in: chapter) else { return nil }
        return year - born
    }

    /// The life stage for an age (the last one whose start it has reached).
    static func stage(_ card: KindCard?, age: Int?) -> KindCard.LifeStage? {
        guard let card, let age else { return nil }
        return card.stages.filter { $0.fromAge <= age }.max { $0.fromAge < $1.fromAge }
    }

    /// How someone looks at a moment. `anchor` is the look as first met (traits, or one plain trait for a look
    /// still written as prose); `viewer` is a character key when the look is for what one character sees (an
    /// illusion they see through is left out), nil for the table and its pictures.
    static func resolve(anchor: [LookTrait], layers: [LookLayer], at m: StoryMoment, card: KindCard? = nil,
                        born: Int? = nil, clock: StoryClock? = nil, viewer: String? = nil, without: Set<String> = []) -> ResolvedLook {
        var active = layers.filter { $0.applies(at: m) && $0.secret != true }
        if let viewer { active.removeAll { $0.seenThroughBy?.contains(viewer) == true } }
        active.sort { $0.start < $1.start }
        let age = Self.age(born: born, clock: clock, chapter: m.chapter)
        var traits = anchor
        if let st = stage(card, age: age) { traits = swapped(traits, st.sets) }
        var sheet: String? = nil
        for l in active where l.paint == .swap { traits = swapped(traits, l.sets ?? [:]); sheet = l.id }
        traits.removeAll { without.contains($0.key) }
        var out = ResolvedLook(look: text(traits), age: age)
        out.chest = traits.first { $0.key == "chest" }
        out.traits = traits
        out.layers = active.map(\.label)
        if let r = active.last(where: { $0.paint == .replace }) {
            let keep = Set(r.keeps ?? [])
            out.chest = nil
            out.traits = []
            let kept = traits.filter { keep.contains($0.key) && $0.key != "chest" }.map { "still with \(lowered(trimmed($0.text)))" }
            out.look = ([trimmed(r.text ?? "")] + kept).filter { !$0.isEmpty }.map(sentence).joined(separator: " ")
            out.replacedBy = r.id
            out.keeps = r.keeps ?? []
            out.showsDesigns = false
            sheet = r.id
            out.onTop = active.filter { $0.paint == .onTop && $0.start <= m }.compactMap { $0.inOtherForms }.map(trimmed)
        } else {
            out.onTop = active.filter { $0.paint == .onTop }.compactMap { $0.text }.map(trimmed)
        }
        if active.contains(where: { $0.dropsDesigns == true }) { out.showsDesigns = false }
        out.sheetLayer = sheet
        for l in active {
            if let s = l.speech { out.speech = s }
            if let v = l.voice { out.voice = v }
        }
        if out.speech == nil { out.speech = card?.speech }
        return out
    }

    /// One look's words for a picture: the resolved look, then the designs (when they show), then on-top changes.
    static func pictureText(_ r: ResolvedLook, designs: [String]) -> String {
        var parts = [r.look]
        if r.showsDesigns { parts += designs }
        parts += r.onTop.map(sentence)
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map(sentence).joined(separator: " ")
    }

    /// The kind's must-show traits as one sentence for a member's sheet ("Like every Kethra: a long thin tail
    /// ending in a tuft, small swept-back black horns."), or nil. Without it, the kind's marks (tails, wings,
    /// height) were lost from members' sheets. What varies now but once was shared stays for a member whose own lines
    /// (`own`) don't say theirs, so an orc nobody gave a skin colour isn't painted with a human's.
    static func mustShowLine(kindName: String, look: String, card: KindCard?, own: [LookTrait]) -> String? {
        let traits = ((card?.mustShow ?? []) + onceShared(card, look: look, own: own)).map { trimmed(KindRules.paintable($0, kindName: kindName)) }.filter { !$0.isEmpty }
        guard !traits.isEmpty else { return nil }
        return "Like every \(kindName), this character has \(traits.joined(separator: ", "))."
    }

    /// The words taken out of the shared ones that still fit the card and the kind's look, for traits `own` says nothing
    /// of. What the app filled in is no pick. `from`: only what came out of the look, or out of the must-show items.
    static func onceShared(_ card: KindCard?, look: String, own: [LookTrait], from: KindCard.Moved.Source? = nil) -> [String] {
        guard let card, let moved = card.moved?.filter({ from == nil || $0.from == from }) else { return [] }
        let said = own.filter { $0.by != .app }
        let lacking = moved.filter { m in
            KindSplit.holds(m, look: look, card: card) && !said.contains { KindSplit.says($0, trait: m.trait, range: card.varies[m.trait] ?? "", of: m.aspect) }
        }
        var out: [String] = []
        // "deep red hair" says "red hair" too.
        for m in lacking where !out.contains(where: { $0.lowercased().hasSuffix(m.was.lowercased()) }) { out.append(m.was) }
        return out
    }

    // MARK: Members of a kind vary

    /// The varying traits in the usual order (known trait keys first).
    static func varyingKeys(_ card: KindCard?) -> [String] {
        let keys = Array((card?.varies ?? [:]).keys)
        return keys.sorted { (beingKeys.firstIndex(of: $0) ?? 99, $0) < (beingKeys.firstIndex(of: $1) ?? 99, $1) }
    }

    /// For a scene where unnamed members of a kind may be in view: every one of them is the kind (its shared
    /// look), and apart from that each looks different within the varying traits. PC test (Qwen Image Edit,
    /// 2026-12-09, dz_T10): the kind's look as one character's line painted one member and a crowd of humans;
    /// variety alone gave varied humans; the kind's look said of every one of them gave a crowd of the kind.
    static func crowdLine(kindName: String, card: KindCard?, shared: String?) -> String? {
        let keys = varyingKeys(card)
        guard let card, !keys.isEmpty else { return nil }
        let ranges = keys.map { "\($0) \(trimmed(card.varies[$0] ?? ""))" }.joined(separator: "; ")
        let kind = shared.map { trimmed(KindRules.paintable($0, kindName: kindName)) }.flatMap { $0.isEmpty ? nil : $0 }
            .map { "Every \(kindName) in the picture, onlookers included, is one of them: \(lowered($0)). Apart from that, each" } ?? "Each"
        return "\(kind) \(kindName) who isn't described above looks different from the others: \(ranges)."
    }

    /// The varying traits a member's own look doesn't say yet (by named trait, or the trait's word in the text):
    /// those the DM must fill for that member, and what the review asks about.
    static func missingVariety(own: [LookTrait], card: KindCard?) -> [String] {
        let text = own.map(\.text).joined(separator: " ").lowercased()
        return varyingKeys(card).filter { key in
            if own.contains(where: { $0.key == key && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) { return false }
            let word = key.hasSuffix("s") ? String(key.dropLast()) : key
            return !text.contains(word)
        }
    }

    /// Members of one kind whose varying traits read the same: pairs of keys, for the review. Each member is
    /// (key, own traits); a trait counts as the same when its words match after case and spacing.
    static func lookAlikes(_ members: [(key: String, traits: [LookTrait])], card: KindCard?) -> [(String, String)] {
        let keys = varyingKeys(card)
        guard !keys.isEmpty else { return [] }
        func value(_ t: [LookTrait], _ k: String) -> String? {
            t.first { $0.key == k }.map { $0.text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        }
        var out: [(String, String)] = []
        for i in members.indices {
            for j in members.indices where j > i {
                let a = members[i].traits, b = members[j].traits
                let compared = keys.filter { value(a, $0) != nil && value(b, $0) != nil }
                if !compared.isEmpty, compared.allSatisfy({ value(a, $0) == value(b, $0) }), compared.count * 2 >= keys.count {
                    out.append((members[i].key, members[j].key))
                }
            }
        }
        return out
    }

    /// The DM's one line about someone in a scene: kind, age, layers in effect and how each ends, how they speak.
    static func dmLine(name: String, kindName: String?, resolved r: ResolvedLook, layers: [LookLayer], at m: StoryMoment,
                       includeSecret: Bool = true) -> String {
        var bits = [name]
        if let kindName { bits.append(kindName) }
        if let age = r.age { bits.append("age \(age)") }
        for l in layers where l.applies(at: m) && (includeSecret || l.secret != true) {
            var s = "\(l.label) (\(l.lasts.rawValue)"
            if let e = l.end { s += ", ends \(e.label.lowercased())" }
            if let u = l.until { s += ", \(u)" }
            if l.secret == true { s += ", secret" }
            bits.append(s + ")")
        }
        if let sp = r.speech { bits.append("speech: \(sp)") }
        return bits.joined(separator: " | ")
    }

    // MARK: Changes over time

    /// A layer ended at a moment (a second end replaces the first). A layer that hadn't started is removed.
    static func end(_ layers: [LookLayer], id: String, at m: StoryMoment) -> [LookLayer] {
        layers.compactMap { l in
            guard l.id == id else { return l }
            if m <= l.start { return nil }
            var e = l
            e.end = m
            return e
        }
    }

    /// The untreated outcome made real: the old layer ends at `m` and a permanent layer starts there.
    static func becomePermanent(_ layers: [LookLayer], id: String, at m: StoryMoment, text: String? = nil) -> [LookLayer] {
        guard let old = layers.first(where: { $0.id == id }) else { return layers }
        var list = end(layers, id: id, at: m)
        var new = old
        new.id = uniqueID(old.id + "-lasting", in: list)
        new.start = m
        new.end = nil
        new.lasts = .permanent
        new.until = nil
        new.leadsTo = nil
        new.leadsBy = nil
        new.sheet = nil
        if let t = text ?? old.leadsTo { new.text = t; new.label = t }
        list.append(new)
        return list
    }

    /// Layers still in effect past their leads-by chapter, as of `m`: the DM was to say by then what they led
    /// to. The upkeep check sends these to the DM.
    static func overdue(_ layers: [LookLayer], at m: StoryMoment) -> [LookLayer] {
        layers.filter { l in
            guard l.applies(at: m) else { return false }
            if let by = l.leadsBy, by <= m { return true }
            return false
        }
    }

    /// The moments the timeline has something to show: the anchor's, each layer's start and end, and `now`.
    static func marks(first: StoryMoment, layers: [LookLayer], now: StoryMoment) -> [StoryMoment] {
        Array(Set([first, now] + layers.flatMap { [$0.start] + [$0.end].compactMap { $0 } })).sorted()
    }

    /// When a change is in effect, for its row: "From chapter 3, turn 2", "Chapter 3 to chapter 5".
    static func span(_ l: LookLayer) -> String {
        guard let e = l.end else { return "From " + l.start.label.lowercased() }
        return l.start.label + " to " + e.label.lowercased()
    }

    /// "eyes: amber wolf eyes" lines into the traits a change swaps (lines without a colon are skipped).
    static func sets(fromLines text: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { continue }
            out[BodyFacts.name(parts[0].lowercased())] = parts[1]
        }
        return out
    }

    static func uniqueID(_ base: String, in layers: [LookLayer]) -> String {
        var id = base, n = 2
        while layers.contains(where: { $0.id == id }) { id = "\(base)-\(n)"; n += 1 }
        return id
    }

    /// A short id from a label.
    static func slug(_ s: String) -> String {
        let words = s.lowercased().split { !$0.isLetter && !$0.isNumber }.prefix(6)
        return words.isEmpty ? "change" : words.joined(separator: "-")
    }

    private static func trimmed(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix(".") { t.removeLast() }
        return t
    }

    private static func sentence(_ s: String) -> String {
        let t = trimmed(s)
        guard let f = t.first else { return "" }
        return f.uppercased() + t.dropFirst() + "."
    }

    private static func lowered(_ s: String) -> String {
        guard let first = s.first, first.isUppercase else { return s }
        if let second = s.dropFirst().first, second.isUppercase { return s }
        return first.lowercased() + s.dropFirst()
    }
}

/// Reference sheets for changes. Tested in ComfyUI with Qwen Image Edit 2511 (2026-12-09, dz_T1*): the old
/// "the same person as in picture 1, now: a large black raven ... keep their face and identity" painted the knight
/// with a raven's head in her surcoat (2 of 2). Words alone, with the kept traits written out, painted a real
/// raven with her green eyes; the anchor's head as picture 1 added nothing. So a replaced body is painted from
/// words only, which also works on every painter, picture or not.
enum LayerSheetRules {
    /// The changes whose own sheet was edited from the anchor's sheet, so it goes out of date with it: the anchor
    /// was painted again (a new emblem on the cloak, a fixed face) and theirs still shows the old one. Left alone:
    /// changes on top (no sheet), a whole new body (painted from words), a look an older story brought along (its
    /// picture is that look's own, which the host may have picked), secret changes, and changes that are over.
    static func followTheAnchor(_ layers: [LookLayer], now: StoryMoment) -> [String] {
        layers.filter { l in
            l.sheet != nil && l.paint == .swap && l.secret != true && (l.end.map { now < $0 } ?? true)
        }.map(\.id)
    }

    /// The sheet of a whole new body (a raven, a wolf, an illusion of someone else).
    static func formPrompt(_ look: String, style: String) -> String {
        let what = trimmed(look)
        return "\(style). Reference painting of \(what.isEmpty ? "a creature" : lowered(what)), entirely as described, with nothing of any other body or clothing. \(formLayout)"
    }

    static let formLayout = "The same one shown three times side by side, identical in every view, in this order from left to right: a front view facing the viewer; a full side profile facing the right edge of the picture; a back view. The whole body fits inside the frame. Plain flat even grey background, the same grey everywhere, with no floor, horizon, vignette or shading."

    /// The sheet of swapped traits, edited from the anchor's sheet in picture 1: only the named traits change.
    static func swapPrompt(_ changes: [String], character: Bool) -> String {
        let list = changes.map(trimmed).filter { !$0.isEmpty }.joined(separator: "; ")
        let keep = character
            ? "the face, hair, clothing, emblems, the three poses, the layout and the plain grey background"
            : "the design, the views, the layout and the background"
        return "The same \(character ? "character sheet" : "reference painting") as picture 1, with only these changes: \(list). Everything else stays exactly as in picture 1: \(keep)."
    }

    /// The changes a swap layer makes, as phrases for the edit ("eyes: amber wolf eyes"). A weight isn't painted.
    static func changes(_ sets: [String: String]) -> [String] {
        sets.filter { $0.key.lowercased() != "weight" }.sorted { $0.key < $1.key }.map { k, v in k == "look" ? v : "\(k): \(trimmed(v))" }
    }

    private static func trimmed(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix(".") { t.removeLast() }
        return t
    }

    private static func lowered(_ s: String) -> String {
        guard let first = s.first, first.isUppercase else { return s }
        if let second = s.dropFirst().first, second.isUppercase { return s }
        return first.lowercased() + s.dropFirst()
    }
}
