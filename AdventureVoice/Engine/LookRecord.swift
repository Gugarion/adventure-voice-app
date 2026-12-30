import Foundation

/// How someone or something looks: one line per fact, each fact in one place. `look` is the lines read as one text.
/// Every change goes through `write`.
struct VisualEntry: Codable, Identifiable, Hashable {
    var key: String
    var kind: String
    var name: String
    /// The look as first met. A character has one line per fact (LookFacts.keys); everything else has one `look` line.
    private(set) var traits: [LookTrait]
    /// File name (in the story's art folder) of an illustration the player picked as this entry's reference.
    var referenceImage: String?
    /// How a speaking character sounds, from the DM ("female, 40s, low and gravelly, Scottish").
    var voice: String?
    /// True when the reference picture is a reference sheet drawn on the PC (rather than a picked scene).
    var sheet: Bool?
    /// A player's photo the character is drawn from (file in the art folder; stays on this phone).
    var photo: String?
    /// The key of this character's kind (a made-up people or species), whose shared look goes in front of theirs.
    var species: String?
    /// How this character's reaction faces are drawn, when the DM has written it (Core/FaceRecipe.swift).
    var face: FaceRecipe?
    /// The shared designs this entry wears or uses (a house sigil, a uniform, a building style), with where.
    var shares: [SharedUse]?
    /// For a shared design: what it is (SharedDesignRules.Form), which decides how pictures show it.
    var form: String?
    /// The moment the story first showed it, the in-world year it was born, and its changes over time.
    var firstMet: StoryMoment?
    var born: Int?
    /// `unconfirmed` while the year of birth (or an age the voice gives) is nobody's statement to this player.
    private(set) var bornBy: LookBy?
    var layers: [LookLayer]?
    /// For a kind: its card (source, must-show traits, life stages, forms, rules, open questions).
    var card: KindCard?
    /// For a shared design: who wears it among those linked through the world record ("serves", "member").
    var wornBy: [String]?
    /// For a place: exterior, interior, landscape or settlement (PlaceRules.Setting).
    var setting: String?
    /// Pictures of what this kind, building style or land looks like (Core/PlateRules.swift), one per role.
    var plates: [Plate]?
    /// The storyteller keeps their true age hidden: the look shows only how old they seem.
    var ageHidden: Bool?
    /// The story once had them as a child and a correction took that away: no confirmation makes an adult's age count.
    private(set) var wasChild: Bool?
    /// The pictures the host approved, each for the look it had then (Core/PictureMarks.swift).
    var approved: [PictureMark]?
    var id: String { key }

    /// `look` is kept as one line until `write` splits it; with `traits` it isn't used.
    init(key: String, kind: String, name: String, look: String = "", referenceImage: String? = nil, voice: String? = nil,
         sheet: Bool? = nil, photo: String? = nil, species: String? = nil, face: FaceRecipe? = nil, shares: [SharedUse]? = nil,
         form: String? = nil, traits: [LookTrait]? = nil, firstMet: StoryMoment? = nil, born: Int? = nil, bornBy: LookBy? = nil,
         layers: [LookLayer]? = nil, card: KindCard? = nil, wornBy: [String]? = nil, setting: String? = nil, plates: [Plate]? = nil,
         ageHidden: Bool? = nil, wasChild: Bool? = nil, approved: [PictureMark]? = nil) {
        self.key = key
        self.kind = kind
        self.name = name
        self.traits = traits ?? (look.isEmpty ? [] : [LookTrait(key: LookFacts.prose, text: look)])
        self.referenceImage = referenceImage
        self.voice = voice
        self.sheet = sheet
        self.photo = photo
        self.species = species
        self.face = face
        self.shares = shares
        self.form = form
        self.firstMet = firstMet
        self.born = born
        self.bornBy = bornBy
        self.layers = layers
        self.card = card
        self.wornBy = wornBy
        self.setting = setting
        self.plates = plates
        self.ageHidden = ageHidden
        self.wasChild = wasChild
        self.approved = approved
    }

    // MARK: Reading

    var look: String { LookFacts.text(traits) }

    func line(_ key: String) -> LookTrait? { traits.first { $0.key == key } }

    /// How this looks at a moment (Core/Dossier.swift): its lines with the layers in effect then, and the
    /// reference picture to paint from (a layer's own sheet, or its own). `card` and `clock` age a member
    /// of a kind; `viewer` leaves out an illusion that character sees through.
    func resolved(at m: StoryMoment, card: KindCard? = nil, clock: StoryClock? = nil, viewer: String? = nil,
                  without: Set<String> = []) -> ResolvedLook {
        DossierRules.resolve(anchor: traits, layers: layers ?? [], at: m, card: card, born: born, clock: clock, viewer: viewer, without: without)
    }

    /// The reference picture for a resolved look: the layer's own sheet when it has one, else its own.
    func referenceImage(for r: ResolvedLook) -> String? {
        guard let id = r.sheetLayer else { return referenceImage }
        return layers?.first { $0.id == id }?.sheet ?? (r.replacedBy == nil ? referenceImage : nil)
    }

    /// What the app filled in: nobody said it.
    var guessed: Set<String> { Set(traits.filter { $0.by == .app }.map(\.key)) }

    /// Their age is the app's guess, or came from a file or turned up later, and the player hasn't confirmed it.
    var ageIsOpen: Bool { bornBy == .unconfirmed || line("age").map { $0.by == .app || $0.by == .unconfirmed } ?? false }

    /// What a picture is held against: what was said of the look, without the weight and what the app filled in.
    var pictureHash: String {
        PlateRules.lookHash(LookFacts.text(kind == "character" ? traits.filter { $0.by != .app && $0.key != "weight" } : traits))
    }

    func age(by clock: StoryClock?) -> Int? {
        DossierRules.age(born: born, clock: clock, chapter: firstMet?.chapter ?? 1)
    }

    /// Someone gave an age, a decade or a year of birth, and it is an adult's: "woman" says nothing of one born fifteen
    /// years ago.
    private func saysAdult(_ clock: StoryClock?) -> Bool {
        let p = AdultLooks.Person(key: key, look: look, voice: voice, age: age(by: clock))
        return AdultLooks.ageIsKnown(p) && p.facts.stage == .adult
    }

    func readsAsChild(_ clock: StoryClock?) -> Bool {
        AdultLooks.facts(look: look, voice: voice, age: age(by: clock)).stage == .child
    }

    func isKnownAdult(_ clock: StoryClock?) -> Bool {
        AdultLooks.isKnownAdult(.init(key: key, look: look, voice: voice, age: age(by: clock),
                                      ageGuessed: ageIsOpen || ageHidden == true || wasChild == true))
    }

    // MARK: Writing

    /// The one way a look changes. A line takes the place of the one with its key, an empty one takes it away, and what
    /// isn't sent stays. A `look` line for a character is a whole new description: it is split into lines, and what it
    /// leaves out goes, but for the body, which stays until something else is said.
    /// The player's lines beat the story's, and both beat the app's. `old`: the entry before this correction, when more
    /// than its look changes with it (voice, year of birth). `asked`: the player asked the storyteller for this.
    /// `also`: further facts this one's people differ in (KindCard.varies).
    @discardableResult
    mutating func write(_ sent: [LookTrait], by author: LookBy = .story, after old: VisualEntry? = nil, asked: Bool = false,
                        also: Set<String> = [], clock: StoryClock?) -> LookWriteResult {
        let before = old ?? self
        var result = LookWriteResult()
        let mark: LookBy? = author == .story ? (asked ? .player : nil) : author
        guard kind == "character" else {
            let text = LookFacts.text(sent).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text != look else { return result }
            if line(LookFacts.prose)?.by == .player, mark != .player { result.kept = [LookFacts.prose]; return result }
            traits = [LookTrait(key: LookFacts.prose, text: text, by: mark)]
            return result
        }
        let isNew = before.traits.isEmpty || before.line(LookFacts.prose) != nil
        splitProse()

        let (lines, whole) = incoming(sent, also: also, &result)
        // Every word of a description counts for who they are, also the ones that belong to no line.
        let said = sent.filter { $0.key.lowercased() == LookFacts.prose }.map(\.text).joined(separator: " ")
        var written: Set<String> = []
        for t in lines {
            let key = t.key, text = t.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let had = line(key)
            if author == .app, let had, had.by != .app { continue }
            // Being asked by the player is no word of theirs on an age.
            if let had, had.by == .player, mark != .player || (key == "age" && author != .player) {
                if had.text != text { result.kept.append(key) }
                continue
            }
            if text.isEmpty {
                traits.removeAll { $0.key == key }
                if had != nil { written.insert(key) }
                continue
            }
            guard let value = had?.text == text ? text : BodyFacts.checked(key, text) else { result.refused.append(key); continue }
            // In a description a capital letter is only where the sentence began.
            if let had, had.text == value || (whole && had.text.caseInsensitiveCompare(value) == .orderedSame) {
                // A description written again says nothing new about the lines it leaves as they were.
                if author == .player, !whole { put(LookTrait(key: key, text: value, by: .player)) }
                continue
            }
            put(LookTrait(key: key, text: value, by: key == "age" && author == .story ? nil : mark))
            written.insert(key)
        }
        if whole {
            let named = Set(lines.map(\.key))
            traits.removeAll { t in
                !named.contains(t.key) && !BodyFacts.keys.contains(t.key) && t.key != "being" && (t.by != .player || mark == .player)
            }
        }
        for key in LookFacts.keys where written.contains(key) { result.moved += takeOut(key, spare: written, asPlayer: mark == .player) }

        settleAge(since: before, isNew: isNew, author: author, written: written, wroteAge: lines.contains { $0.key == "age" }, clock)
        if before.readsAsChild(clock) || AdultLooks.facts(look: said).stage == .child, !readsAsChild(clock) { wasChild = true }
        let adult = isKnownAdult(clock)
        if !adult {
            result.refused += traits.filter { BodyFacts.adultOnly.contains($0.key) && written.contains($0.key) }.map(\.key)
            traits.removeAll { BodyFacts.adultOnly.contains($0.key) }
        }
        fillIn(written: written, said: said, isNew: isNew, refused: result.refused, adult: adult, clock)
        traits = LookFacts.sorted(traits)
        result.clashes = LookFacts.clashes(traits)
        keepMarks(from: before)
        return result
    }

    /// The player says this age is right.
    mutating func confirmAge() {
        if let t = line("age") {
            let before = self
            put(LookTrait(key: "age", text: t.text, by: .player))
            keepMarks(from: before)
        }
        if bornBy != nil { bornBy = .player }
    }

    /// The calendar changed under someone the story has met: nobody grows up by it.
    mutating func calendarChanged(from old: StoryClock?, to new: StoryClock?) {
        guard kind == "character" else { return }
        if readsAsChild(old), !readsAsChild(new) { wasChild = true }
        if age(by: old) != nil, !isKnownAdult(old), isKnownAdult(new) { bornBy = .unconfirmed }
    }

    private mutating func put(_ t: LookTrait) {
        if let i = traits.firstIndex(where: { $0.key == t.key }) { traits[i] = t } else { traits.append(t) }
    }

    /// A character made from plain words gets a line per fact. Words that belong to no line are kept with the marks.
    private mutating func splitProse() {
        guard let prose = line(LookFacts.prose) else { return }
        let split = LookSplit.split(prose.text)
        traits.removeAll { $0.key == LookFacts.prose }
        for t in split.lines where line(t.key) == nil { traits.append(LookTrait(key: t.key, text: t.text, by: prose.by)) }
        let rest = split.left.joined(separator: ", ")
        guard !rest.isEmpty else { return }
        put(LookTrait(key: "marks", text: [line("marks")?.text, rest].compactMap { $0 }.joined(separator: ", "), by: prose.by))
    }

    /// What was sent, as one line per known fact.
    private func incoming(_ sent: [LookTrait], also: Set<String>, _ result: inout LookWriteResult) -> (lines: [LookTrait], whole: Bool) {
        var out: [LookTrait] = [], whole = false
        func add(_ t: LookTrait) {
            if let i = out.firstIndex(where: { $0.key == t.key }) {
                if !t.text.isEmpty { out[i].text += (out[i].text.isEmpty ? "" : ", ") + t.text }
            } else { out.append(t) }
        }
        for t in sent {
            let key = t.key.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if key == LookFacts.prose {
                let split = LookSplit.split(t.text)
                result.left += split.left + split.figure
                whole = whole || !split.lines.isEmpty
                split.lines.forEach(add)
            } else if let known = LookFacts.line(for: t, key: key, also: also) {
                add(known)
            } else {
                result.unknown.append(t.key)
            }
        }
        return (out, whole)
    }

    /// Takes the fact just written out of the other lines, where the wording is certain. Returns the words taken out.
    private mutating func takeOut(_ key: String, spare: Set<String>, asPlayer: Bool) -> [String] {
        var gone: [String] = []
        for i in traits.indices where traits[i].key != key && LookFacts.mixed.contains(traits[i].key) && !spare.contains(traits[i].key) {
            guard asPlayer || traits[i].by != .player, let cut = LookFacts.without(key, traits[i].text) else { continue }
            gone += cut.gone
            traits[i].text = cut.rest
        }
        traits.removeAll { $0.text.isEmpty }
        return gone
    }

    /// An adult's age that turns up later, on someone who had none or was a child, is nobody's statement until the
    /// player confirms it, and an open one stays open whatever is sent for it. A new year of birth counts even while
    /// the story has no clock to make an age of it.
    private mutating func settleAge(since before: VisualEntry, isNew: Bool, author: LookBy, written: Set<String>, wroteAge: Bool, _ clock: StoryClock?) {
        // The app's guess doesn't stay beside a year of birth, nor beside other words for who they are.
        if born != nil || written.contains("gender") { traits.removeAll { $0.key == "age" && $0.by == .app } }
        if author == .player, wroteAge, line("age")?.by == .player {
            if bornBy != nil { bornBy = .player }
            return
        }
        guard !isNew else { return }
        let newYear = born != nil && born != before.born
        guard before.ageIsOpen || newYear || (!before.saysAdult(clock) && saysAdult(clock)) else { return }
        if let t = line("age"), t.by == nil { put(LookTrait(key: "age", text: t.text, by: .unconfirmed)) }
        if newYear || line("age") == nil { bornBy = .unconfirmed }
    }

    /// What nobody said is filled in: the same values for the same character every time. Never an age for someone the
    /// story has met, nor the skin of someone who has a picture.
    private mutating func fillIn(written: Set<String>, said: String, isNew: Bool, refused: [String], adult: Bool, _ clock: StoryClock?) {
        if !written.isDisjoint(with: ["age", "gender", "build"]) {
            traits.removeAll { $0.by == .app && ["height", "build", "fitness"].contains($0.key) }
        }
        let pictured = sheet == true || photo != nil || referenceImage != nil
        traits += BodyFacts.missing(traits: traits, look: [said, look].filter { !$0.isEmpty }.joined(separator: " "), voice: voice, key: key, isMember: species != nil,
                                    hasBorn: born != nil, bornAge: age(by: clock), knownAdult: adult)
            .filter { ($0.key != "age" || (isNew && !refused.contains("age"))) && ($0.key != "skin" || isNew || !pictured) }
            .map { LookTrait(key: $0.key, text: $0.text, by: .app) }
    }

    /// The words are the same and only who said them changed: pictures and approvals for them still hold.
    private mutating func keepMarks(from before: VisualEntry) {
        if before.look == look { carryMarks(from: before.pictureHash) }
    }

    /// Pictures and approvals that held for the look with this hash hold for the look as it is now. Others stay stale.
    private mutating func carryMarks(from was: String) {
        let now = pictureHash
        guard was != now else { return }
        plates = plates?.map { var p = $0; if p.lookHash == was { p.lookHash = now }; return p }
        approved = approved?.map { var m = $0; if m.lookHash == was { m.lookHash = now }; return m }
    }

    // MARK: A people's detail is shared or varies

    /// Takes out of a people's shared words what `varies` already covers; the words are kept in the card's `moved`.
    /// What the player wrote and what contradicts the range stays as it is. Doing it again changes nothing. No picture
    /// goes stale by it. Returns the overlaps left, for the host to settle.
    @discardableResult
    mutating func settle() -> [KindSplit.Overlap] {
        guard kind == KindRules.kind, var c = card else { return [] }
        var open = overlaps(c)
        guard c.by != .player else { return open }
        let hash = pictureHash
        // Each move makes a text shorter, so this ends.
        while let m = open.lazy.compactMap({ [self] in move($0, c) }).first {
            take(m, &c)
            open = overlaps(c)
        }
        card = c
        carryMarks(from: hash)
        return open
    }

    /// The same after changes the host accepted (the review's Apply all), also on their own card or look: they said yes
    /// to the new range or words. What was in both lists before stays theirs to settle.
    mutating func settle(since old: VisualEntry) {
        settle()
        guard kind == KindRules.kind, let c = card else { return }
        let had = old.overlaps(old.card ?? KindCard())
        for o in overlaps(c) where o.isCovered && !had.contains(where: { $0.trait == o.trait && $0.aspect == o.aspect }) {
            _ = settle(.init(trait: o.trait, differs: true, words: o.words.map { $0.lowercased() }), hostAsked: true)
        }
    }

    /// What is shared and varies at once and only the host can settle. Not on a card the host saved: that page shows it
    /// to them, and what they put back on purpose isn't asked about.
    var openOverlaps: [KindSplit.Overlap] {
        guard kind == KindRules.kind, let c = card, c.by != .player else { return [] }
        return overlaps(c).filter { move($0, c) == nil && move($0, c, byHost: true) != nil }
    }

    /// The DM settles one detail of a saved people: it differs, so its words leave the shared text, or every member has
    /// it, so the range loses it. Nothing else can change this way. Gives what to tell the DM, or why nothing changed.
    /// `hostAsked`: the host said so, on their own turn. No picture goes stale by it.
    mutating func settle(_ s: KindSplit.Settle, hostAsked: Bool) -> Result<String, LookToolError> {
        let old = card ?? KindCard(), who = name
        let trait = KindSplit.trait(s.trait, words: s.words, in: old.varies) ?? s.trait
        let said = s.words.joined(separator: " ")
        func no(_ why: String) -> Result<String, LookToolError> {
            .failure(LookToolError("\(who), \(trait): not settled. \(why) The shared look is unchanged."))
        }
        let askHost = "Only the host can settle this: ask them once, in [brackets], and send it again with player_asked when they have answered."
        guard kind == KindRules.kind else { return no("It isn't a species.") }
        let open = overlaps(old).filter { $0.trait == trait }
        var e = self, c = old

        guard s.differs else {
            guard let range = old.varies[trait], let o = open.first(where: { s.words.isEmpty || KindSplit.has(s.words, $0) }) else {
                return no("Nothing about it is both shared and varying.")
            }
            guard hostAsked else { return no(askHost) }
            let others = KindSplit.varying(trait: trait, range: range).subtracting([o.aspect])
            let left = s.range ?? ""
            guard KindSplit.onlyLoses(left, from: range) else { return no("`range` may only lose words of \"\(range)\".") }
            guard others.isSubset(of: KindSplit.varying(trait: trait, range: left)) else {
                return no("Send `range` as \"\(range)\" with only the \(o.aspect.rawValue) taken out: the rest still varies.")
            }
            let kept = left.contains { $0.isLetter } ? left : nil
            c.varies[trait] = kept
            guard !overlaps(c).contains(where: { $0.trait == trait && $0.aspect == o.aspect }) else {
                return no("`range` still leaves the \(o.aspect.rawValue) open.")
            }
            c.moved = (c.moved ?? []) + [.init(trait: trait, was: range, words: [], aspect: o.aspect, from: .varies, full: range, left: kept)]
            card = c
            return .success("\(who): every member has \(o.was), so that no longer varies.")
        }

        guard !s.words.isEmpty else { return no("Send `words`: the describing words to take out of the shared look.") }
        guard !KindSplit.namesPart(s.words, trait: trait) else {
            return no("\"\(said)\" names the part itself; send only the words for how it looks.")
        }
        guard let range = old.varies[trait] ?? s.range, range.contains(where: { $0.isLetter }) else {
            return no("Send `range`: what members differ between.")
        }
        c.varies[trait] = KindSplit.range(range, with: s.words)
        let hits = overlaps(c).filter { $0.trait == trait && KindSplit.has(s.words, $0) }
        var texts: [(place: KindSplit.Place, text: String)] = [(.look, line(LookFacts.prose)?.text ?? "")]
        for (n, item) in old.mustShow.enumerated() { texts.append((.mustShow(n), item)) }
        // All of the words, right before the part: a longer or shorter phrase isn't what the DM read.
        let places = texts.filter { t in
            KindSplit.without(s.words, trait: trait, in: t.text) != t.text && KindSplit.cover(s.words, hits.filter { $0.place == t.place })
        }.map(\.place)
        guard !places.isEmpty else { return no("\"\(said)\" doesn't stand right before that part in the shared look or must_show.") }
        let isTheirs = old.by == .player || (places.contains(.look) && line(LookFacts.prose)?.by == .player)
        let contradicts = open.contains { o in hits.contains { $0.aspect == o.aspect } }
        // What the host said they all have is theirs to open again.
        let opened = KindSplit.varying(trait: trait, range: c.varies[trait] ?? "")
        // A yes about these words says nothing of another thing they said is the same for all.
        let was = KindSplit.varying(trait: trait, range: old.varies[trait] ?? ""), about = Set(hits.map(\.aspect))
        let others = opened.subtracting(was).subtracting(about).filter { old.isShared($0, of: trait) }.map(\.rawValue).sorted()
        guard !hostAsked || others.isEmpty else {
            return no("The host said every member has the same \(others.joined(separator: " and ")): send `range` without it.")
        }
        guard hostAsked || !(isTheirs || contradicts || opened.contains { old.isShared($0, of: trait) }) else { return no(askHost) }
        c.moved?.removeAll { $0.from == .varies && opened.contains($0.aspect) && KindSplit.samePart($0.trait, trait) }
        if c.moved?.isEmpty == true { c.moved = nil }

        // Only the texts that have all of the words. Last first: an item that goes whole moves the later ones up.
        for place in places.reversed() {
            // Each move makes a text shorter, so this ends.
            while let o = e.overlaps(c).first(where: { $0.place == place && $0.trait == trait && KindSplit.has(s.words, $0) }) {
                guard var m = e.move(o, c, byHost: true) else { return no("Nothing would be left of the look without \"\(said)\".") }
                if let had = old.varies[trait], had != c.varies[trait] { (m.moved.rangeBefore, m.moved.rangeAfter) = (had, c.varies[trait]) }
                e.take(m, &c)
                if m.moved.left == nil { break }
            }
        }
        e.card = c
        e.carryMarks(from: pictureHash)
        self = e
        return .success(KindRules.movedNote(who, [trait]))
    }

    /// This people with its look as it was before the app took words out, one step back at a time, newest first. Empty
    /// when nothing was taken out of the look, or somebody has changed the look since.
    var beforeMoves: [VisualEntry] {
        var out: [VisualEntry] = [], e = self
        for (i, m) in (card?.moved ?? []).enumerated().reversed() where m.from == .look {
            guard let l = e.line(LookFacts.prose), l.text == m.left else { break }
            e.put(LookTrait(key: LookFacts.prose, text: m.full, by: l.by))
            e.card?.moved?.remove(at: i)
            out.append(e)
        }
        return out
    }

    /// The host saves the card. Emptied, it can't keep the words taken out of the look, so they go back there.
    mutating func setCardByHost(source: String?, mustShow: [String], varies: [String: String]) {
        let new = (card ?? KindCard()).setByHost(source: source, mustShow: mustShow, varies: varies)
        if new == nil, let old = beforeMoves.last?.line(LookFacts.prose) {
            let hash = pictureHash
            put(old)
            carryMarks(from: hash)
        }
        card = new
    }

    /// Whether a picture painted from these words shows this look: they are the look, or were before the app took out
    /// what varies.
    func isLook(_ words: String) -> Bool { look == words || beforeMoves.contains { $0.look == words } }

    private func overlaps(_ c: KindCard) -> [KindSplit.Overlap] {
        KindSplit.overlaps(look: line(LookFacts.prose)?.text ?? "", card: c)
    }

    private typealias Move = (place: KindSplit.Place, moved: KindCard.Moved)

    private mutating func take(_ m: Move, _ c: inout KindCard) {
        switch m.place {
        case .look:
            put(LookTrait(key: LookFacts.prose, text: m.moved.left ?? "", by: line(LookFacts.prose)?.by))
        case .mustShow(let n):
            if let left = m.moved.left { c.mustShow[n] = left } else { c.mustShow.remove(at: n) }
        }
        if c.moved?.contains(m.moved) != true { c.moved = (c.moved ?? []) + [m.moved] }
    }

    /// What taking this overlap out would do, or nil when the app may not or can't. `byHost`: the host wants it, so
    /// their own words and what contradicts the range may go too.
    private func move(_ o: KindSplit.Overlap, _ c: KindCard, byHost: Bool = false) -> Move? {
        guard byHost || (o.isCovered && !c.isShared(o.aspect, of: o.trait)) else { return nil }
        let full: String, from: KindCard.Moved.Source
        switch o.place {
        case .look:
            guard let l = line(LookFacts.prose), l.by != .player || byHost else { return nil }
            full = l.text
            from = .look
        case .mustShow(let n):
            full = c.mustShow[n]
            from = .mustShow
        }
        let left = KindSplit.without(o.words, trait: o.trait, in: full)
        guard left != full, left != nil || from == .mustShow else { return nil }
        return (o.place, .init(trait: o.trait, was: o.was, words: o.words, aspect: o.aspect, from: from, full: full, left: left))
    }

    /// The player wants words shared again that the app took out. The text goes back as it was if nobody has changed
    /// it since; if somebody has, the words join what every member shows. The app leaves this card alone from then on.
    mutating func putBack(_ m: KindCard.Moved) {
        guard var c = card, let i = c.moved?.lastIndex(of: m) else { return }
        c.moved?.remove(at: i)
        if c.moved?.isEmpty == true { c.moved = nil }
        c.by = .player
        if let had = m.rangeBefore, c.varies[m.trait] == m.rangeAfter { c.varies[m.trait] = had }
        let hash = pictureHash
        if m.from == .varies {
            c.varies[m.trait] = m.full
        } else if m.from == .look, let l = line(LookFacts.prose), l.text == m.left {
            put(LookTrait(key: LookFacts.prose, text: m.full, by: l.by))
        } else if m.from == .mustShow, let left = m.left, let n = c.mustShow.firstIndex(of: left) {
            c.mustShow[n] = m.full
        } else {
            let text = m.from == .mustShow && m.left == nil ? m.full : m.was
            if !c.mustShow.contains(text) { c.mustShow.append(text) }
        }
        card = c
        carryMarks(from: hash)
    }

    // MARK: Between stories and universes

    /// The chest size stays with this story: it isn't in a shared file, nor a difference between two versions.
    mutating func dropChest() {
        traits.removeAll { $0.key == "chest" }
        layers = layers?.map { var l = $0; l.sets = l.sets?.filter { BodyFacts.name($0.key) != "chest" }; return l }
    }

    /// Only what was really said, by whoever, for comparing two versions.
    mutating func dropAuthors() {
        traits = LookFacts.sorted(traits.filter { $0.by != .app }.map { LookTrait(key: $0.key, text: $0.text) })
        bornBy = nil
        wasChild = nil
    }

    /// Cut to a shared file's length.
    mutating func capLines(_ cap: (String) -> String) {
        for i in traits.indices { traits[i].text = cap(traits[i].text) }
    }

    /// The universe's version of a look, taken into a story that has its own (`mine`): what the player set stays, what
    /// nobody stated there gives way to what this story has, a hidden age stays hidden, and an adult's age counts as
    /// stated only when this story already had one.
    mutating func keepOwn(of mine: VisualEntry, clock: StoryClock?) {
        ageHidden = mine.ageHidden
        guard kind == "character" else {
            if let own = mine.line(LookFacts.prose), own.by == .player { traits = [own] }
            return
        }
        for t in mine.traits {
            let theirs = line(t.key)
            if t.by == .player || t.key == "chest" || (BodyFacts.keys.contains(t.key) && (theirs == nil || theirs?.by == .app)) { put(t) }
        }
        if mine.wasChild == true || (mine.readsAsChild(clock) && !readsAsChild(clock)) { wasChild = true }
        // Whether this story already has a stated adult's age.
        let had = mine.saysAdult(clock) && !mine.ageIsOpen
        if born == nil { bornBy = nil } else if born == mine.born { bornBy = mine.bornBy } else { bornBy = had ? nil : .unconfirmed }
        if !had, saysAdult(clock) {
            if let t = line("age") {
                if t.by == nil { put(LookTrait(key: "age", text: t.text, by: .unconfirmed)) }
            } else { bornBy = .unconfirmed }
        }
        if !isKnownAdult(clock) { traits.removeAll { BodyFacts.adultOnly.contains($0.key) } }
        traits = LookFacts.sorted(traits)
    }

    /// From someone else's file: every age in it is theirs to claim, not this player's, and a chest size stays out.
    mutating func fromElsewhere() {
        guard kind == "character" else { return }
        dropChest()
        ageHidden = nil
        traits = traits.map { t in LookTrait(key: t.key, text: t.text, by: t.by == .app ? .app : t.key == "age" ? .unconfirmed : nil) }
        let elsewhere = line("age") == nil && AdultLooks.ageIsKnown(.init(key: key, look: look, voice: voice))
        bornBy = born != nil || elsewhere ? .unconfirmed : nil
    }
}

/// What came of a change to a look.
struct LookWriteResult: Equatable {
    /// Not saved: the value isn't one of its kind, or the character isn't a known adult.
    var refused: [String] = []
    /// Not saved: no such line.
    var unknown: [String] = []
    /// Not saved: the player set it.
    var kept: [String] = []
    /// Words of a description that belong to no line. Not saved.
    var left: [String] = []
    /// Words taken out of another line, since the new line says the fact now.
    var moved: [String] = []
    /// Other lines that may still say something else about a fact.
    var clashes: [LookFacts.Clash] = []

    /// What the storyteller is told about several changes.
    static func note(_ all: [(name: String, result: LookWriteResult)]) -> String? {
        func list(_ part: (LookWriteResult) -> [String]) -> String? {
            let l = all.filter { !part($0.result).isEmpty }.map { "\($0.name): \(part($0.result).joined(separator: ", "))" }
            return l.isEmpty ? nil : l.joined(separator: "; ")
        }
        let keys = LookFacts.keys.joined(separator: ", ")
        let notes: [String?] = [
            BodyFacts.refusedNote(all.map { (name: $0.name, keys: $0.result.refused) }),
            list { $0.unknown }.map { "Not saved, there is no such trait (use \(keys)): \($0)." },
            list { $0.kept }.map { "Kept, the player set it: \($0)." },
            list { $0.left }.map { "Not saved, send it again under the trait it belongs to: \($0)." },
            list { $0.clashes.map(\.words) }.map { "Two traits may disagree, correct the one that's wrong: \($0)." },
        ]
        let said = notes.compactMap { $0 }
        return said.isEmpty ? nil : said.joined(separator: " ")
    }
}

/// The facts a character's look is made of, and what is certain about their wording.
enum LookFacts {
    /// A look in one piece: what everything but a character has.
    static let prose = "look"
    static let keys = DossierRules.beingKeys
    /// The lines that may say another line's fact in passing. Clothing and what is carried never do.
    static let mixed: Set<String> = ["being", "gender", "skin", "face", "hair", "marks"]

    struct Clash: Equatable {
        var line: String
        var fact: String
        var word: String
        /// face still says "gaunt" (build)
        var words: String { "\(line) still says \"\(word)\" (\(fact))" }
    }

    /// Other names a fact is sent under.
    private static let others: [(pattern: String, key: String)] = [
        ("species|race|people|kind|creature", "being"),
        ("sex", "gender"),
        ("physique|body|figure", "build"),
        ("complexion|fur|scales|hide", "skin"),
        ("expression|features|nose|mouth|jaw", "face"),
        ("eye|eye colou?r", "eyes"),
        ("hair colou?r|hairstyle|beard|facial hair", "hair"),
        ("horns?|wings?|tail|ears?|scars?|tattoos?|glow|mark|distinguishing marks?", "marks"),
        ("clothes|outfit|hood|cloak|armou?r|jewell?ery", "clothing"),
        ("shoes|boots", "footwear"),
        ("weapons?|gear|carries|carrying", "carried"),
    ]

    /// A sent line under the key it's saved with, or nil when there is no such fact.
    static func line(for t: LookTrait, key: String, also: Set<String>) -> LookTrait? {
        let key = BodyFacts.name(key)
        if keys.contains(key) || BodyFacts.keys.contains(key) || also.contains(key) { return LookTrait(key: key, text: t.text) }
        let spaced = key.replacingOccurrences(of: "_", with: " ")
        guard let to = others.first(where: { spaced.range(of: "^(?:\($0.pattern))$", options: .regularExpression) != nil })?.key else { return nil }
        // "horns: curled" keeps saying what is curled.
        return LookTrait(key: to, text: t.text.isEmpty ? "" : DossierRules.named(LookTrait(key: spaced, text: t.text)))
    }

    /// A whole description as what `write` takes. Words that belong to no certain line go where `placed` says (an empty
    /// key leaves them out), else with the marks.
    static func described(_ text: String, of e: VisualEntry, placed: [String: String] = [:]) -> [LookTrait] {
        let whole = LookTrait(key: prose, text: text)
        guard e.kind == "character" else { return [whole] }
        return [whole] + LookSplit.split(text).left.compactMap { words in
            let key = placed[words] ?? "marks"
            return key.isEmpty ? nil : LookTrait(key: key, text: words)
        }
    }

    /// A look written as plain words stays exactly as written: pictures are held against it.
    static func text(_ traits: [LookTrait]) -> String {
        if traits.count == 1, traits[0].key == prose { return traits[0].text }
        return DossierRules.text(traits)
    }

    static func sorted(_ traits: [LookTrait]) -> [LookTrait] {
        traits.enumerated().sorted { a, b in
            let ia = keys.firstIndex(of: a.element.key) ?? keys.count + a.offset
            let ib = keys.firstIndex(of: b.element.key) ?? keys.count + b.offset
            return ia < ib
        }.map(\.element)
    }

    private static let tens = #"(?:teens|(?:twen|thir|for|fif|six|seven|eigh|nine)ties|[1-9]0s)"#
    private static let tones = #"(?:pale|fair|light|dark|tan|tanned|brown|dark[\s-]brown|light[\s-]brown|black|white|olive|light[\s-]olive|warm[\s-]tan|sallow|ruddy|grey|gray|green|blue)"#
    private static let shapes = #"(?:lean|slim|slender|slight|thin|wiry|lanky|stocky|sturdy|burly|broad|heavy|heavyset|stout|plump|average|athletic|muscular|petite|tall|short|bony|gaunt)"#

    /// The wordings of a fact that can't mean anything else.
    private static func certain(_ key: String) -> String? {
        switch key {
        case "age": return #"(?:about\s+|around\s+)?\d+\s+years\s+old|\d+-year-old|aged\s+(?:about\s+)?\d+|(?:in\s+)?(?:his|her|their)\s+(?:early\s+|mid[\s-]*|middle\s+|late\s+)?"# + tens
        case "height": return #"(?:about\s+|around\s+)?(?:\d+(?:[.,]\d+)?\s*(?:cm|m)|\d+\s*(?:ft|feet|foot)(?:\s*\d+\s*(?:in|inch|inches))?)(?:\s+tall)?"#
        case "weight": return #"(?:weigh(?:s|ing)\s+)?(?:about\s+)?\d+(?:[.,]\d+)?\s*(?:kg|kilos?|pounds?|lbs?)"#
        case "build": return #"(?:with\s+)?(?:(?:an?|his|her|their)\s+)?(?:"# + shapes + #"[\s,]+)+(?:build|frame|body|physique)"#
        case "fitness": return #"(?:very\s+fit|fit|average|weak)\s+fitness|physically\s+fit"#
        case "skin": return #"(?:with\s+)?(?:(?:his|her|their)\s+)?"# + tones + #"\s+(?:skin|complexion)|"# + tones + "-skinned"
        default: return nil
        }
    }

    /// A line without another fact it also says, and the words taken out; nil when it says nothing of it for certain.
    static func without(_ key: String, _ text: String) -> (rest: String, gone: [String])? {
        guard let pattern = certain(key),
              let re = try? NSRegularExpression(pattern: #"(?<![\w.,-])(?:"# + pattern + #")(?![\w-])"#, options: .caseInsensitive) else { return nil }
        let found = re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
        guard !found.isEmpty else { return nil }
        var rest = ""
        var at = text.startIndex
        for r in found {
            rest += text[at..<r.lowerBound]
            at = r.upperBound
        }
        rest += text[at...]
        let tidy: [(String, String)] = [
            (#"\s+([,.;])"#, "$1"),
            (#"(?:[,;]\s*)+([,.;])"#, "$1"),
            (#"[ \t]{2,}"#, " "),
            (#"^(?:[\s,.;]|(?:and|with|of|who\s+is)\s)+"#, ""),
            (#"(?:[\s,;]|\s(?:and|with|of|who\s+is|is))+$"#, ""),
        ]
        for (p, w) in tidy { rest = rest.replacingOccurrences(of: p, with: w, options: [.regularExpression, .caseInsensitive]) }
        return (rest, found.map { String(text[$0]) })
    }

    private static let doubts: [(fact: String, pattern: String)] = [
        ("build", #"\b(?:gaunt|emaciated|skeletal|bony|scrawny|plump|obese|fat|burly|muscular|wiry)\b"#),
        ("skin", #"\b(?:pale|pallid|ashen|sallow)(?=\s*(?:[,.;]|$)|\s+(?:and|face|skin)\b)|\b[\w-]+-skinned\b"#),
        ("age", #"\b(?:young|youthful|elderly|aged|middle-aged|ancient)\b"#),
    ]

    /// Words in one line about a fact another line gives in other words. Only pointed out: which is right isn't certain.
    static func clashes(_ traits: [LookTrait]) -> [Clash] {
        var out: [Clash] = []
        for d in doubts {
            guard let own = traits.first(where: { $0.key == d.fact }), own.by != .app else { continue }
            for t in traits where t.key != d.fact && mixed.contains(t.key) {
                guard let r = t.text.range(of: d.pattern, options: [.regularExpression, .caseInsensitive]) else { continue }
                let word = String(t.text[r])
                if own.text.range(of: word, options: .caseInsensitive) == nil { out.append(Clash(line: t.key, fact: d.fact, word: word)) }
            }
        }
        return out
    }
}

/// The files looks are kept in. An older one is never read here: it is converted outside the app.
enum LookFile {
    static let format = 3
    /// In a story's folder: its looks, and those it began with from its universe.
    static let story = "looks-3.json"
    static let base = "base-looks-3.json"
    static let olderStory = "visual.json"
    /// A story's looks as they were before the app first moved words of its peoples (VisualEntry.settle).
    static let beforeMoves = "looks-3-before-moves.json"

    enum State: Hashable {
        case none, ready, needsConverting, newerApp

        /// Its looks can't be read here, so nothing opens it, writes to it or builds on it.
        var isBlocked: Bool { self == .needsConverting || self == .newerApp }

        /// On its card.
        var line: String? {
            switch self {
            case .none, .ready: nil
            case .needsConverting: "Needs converting"
            case .newerApp: "Needs a newer version of the app"
            }
        }

        /// Why `what` ("story", "universe") can't be used.
        func reason(_ what: String) -> String? {
            switch self {
            case .none, .ready: nil
            case .needsConverting: "This \(what) needs converting. An older version of the app made it, and this one keeps characters' looks in a new way."
            case .newerApp: "This \(what) was made with a newer version of the app. Update the app to use it."
            }
        }
    }

    /// Thrown while reading looks of another format, so the file is left where it is and not taken for a damaged one.
    struct OtherFormat: Error {}

    private struct Head: Decodable { var format: Int? }

    static func state(of data: Data) -> State {
        // One that can't be read at all is damaged, not old: loading it sets it aside (StoryStore.load).
        guard let head = try? JSONDecoder().decode(Head.self, from: data) else { return .ready }
        let n = head.format ?? 0
        return n == format ? .ready : n > format ? .newerApp : .needsConverting
    }

    /// A story's folder. Reads the file: for when a story is opened or listed, not for a drawing loop.
    static func state(in folder: URL) -> State {
        let old = FileManager.default.fileExists(atPath: folder.appendingPathComponent(olderStory).path)
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(story)) else { return old ? .needsConverting : .none }
        let now = state(of: data)
        // Damaged, with the file it was made from still here: it can be made again.
        return now == .ready && old && !reads(folder.appendingPathComponent(story)) ? .needsConverting : now
    }

    /// Whether a file of looks can be read from its first word to its last.
    static func reads(_ url: URL) -> Bool {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: url)).flatMap { try? decoder.decode(VisualGuide.self, from: $0) } != nil
    }

    /// The file that takes an older one's place, by its path: until it is here, the older one isn't deleted for another device.
    static func successor(of path: String) -> String? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 3, parts[0] == "Stories", let new = [olderStory: story, "base-looks.json": base][parts[2]] else { return nil }
        return (parts.dropLast() + [new]).joined(separator: "/")
    }
}

extension VisualGuide {
    /// With what varies taken out of every people's shared words. The same words in give the same out, and twice is
    /// the same as once, so it runs at every read instead of rewriting files.
    func settled() -> VisualGuide {
        var out = self
        for i in out.entries.indices where out.entries[i].kind == KindRules.kind { out.entries[i].settle() }
        return out
    }
}

/// Which stories' looks were looked at for `keepLooksBeforeMoves` in this run, and the copies still to be written.
final class LooksAside {
    let lock = NSLock()
    var done: Set<String> = []
    var waiting: [String: Data] = [:]
    var write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
}

extension StoryStore {
    /// Before the first save that carries moved words: the file as it is goes aside, once. Nothing deletes or
    /// replaces that copy. Looked at once per story and run; a copy that couldn't be written is tried again at every
    /// save, from the file as it was.
    func keepLooksBeforeMoves(_ new: VisualGuide, for s: StoryMeta) {
        let file = dir(s).appendingPathComponent(LookFile.story), aside = dir(s).appendingPathComponent(LookFile.beforeMoves)
        guard new.entries.contains(where: { $0.card?.moved != nil }) else { return }
        looksAside.lock.lock()
        defer { looksAside.lock.unlock() }
        guard !looksAside.done.contains(aside.path) else { return }
        var data = looksAside.waiting[aside.path]
        if FileManager.default.fileExists(atPath: aside.path) {
            data = nil
        } else if data == nil, FileManager.default.fileExists(atPath: file.path) {
            // A file that can't be read now is looked at again at the next save.
            guard let now = try? Data(contentsOf: file), let old = load(VisualGuide.self, file) else { return }
            if old.settled() != old { data = now }
        }
        do {
            if let data { try looksAside.write(data, aside) }
            looksAside.done.insert(aside.path)
            looksAside.waiting[aside.path] = nil
        } catch {
            looksAside.waiting[aside.path] = data
            report("Couldn't keep a copy of the story's looks: \(error.localizedDescription)")
        }
    }

    func looksState(of s: StoryMeta) -> LookFile.State { LookFile.state(in: dir(s)) }

    /// The state of what new stories in a universe begin with; none for a universe without a seed.
    func seedState(of u: UniverseMeta) -> LookFile.State {
        (try? Data(contentsOf: seedDir(u).appendingPathComponent("looks.json"))).map { LookFile.state(of: $0) } ?? .none
    }
}
