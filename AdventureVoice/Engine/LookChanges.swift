import Foundation

extension VisualEntry {
    /// Corrects the anchor (the look as first met) with plain words: it was always like this.
    mutating func setAnchor(_ text: String) {
        look = text
        traits = nil
    }

    /// Corrects the anchor trait by trait.
    mutating func setAnchor(traits list: [LookTrait]) {
        let kept = list.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        traits = kept.isEmpty ? nil : kept
        look = DossierRules.text(kept)
    }

    /// A new or corrected character's body traits: what a correction didn't mention stays as saved, and what nobody
    /// ever said of a new character is filled in and marked as guessed (BodyFacts). `old`: the entry before this
    /// correction; one from before the app filled them only keeps what it has. Returns the sent traits not saved.
    /// `clock`: the story's, which turns a year of birth into an age.
    mutating func settleBody(after old: VisualEntry?, clock: StoryClock?) -> [String] {
        guard kind == "character" else { return [] }
        let saved = old?.anchorTraits ?? []
        var refused: [String] = []
        // The values that hold; what is saved already is left alone, so an old story's look never changes by itself.
        // The same words, at most split into traits anew, are saved as they are: only the chest isn't among the words.
        let sameWords = old.map { $0.look == look } ?? false
        var list = BodyFacts.weightApart(anchorTraits).compactMap { t -> LookTrait? in
            guard BodyFacts.keys.contains(t.key), !saved.contains(t), !sameWords || t.key == "chest" else { return t }
            if let text = BodyFacts.checked(t.key, t.text) { return LookTrait(key: t.key, text: text) }
            refused.append(t.key)
            return nil
        }
        // Only a value that holds takes the place of a saved one.
        let kept = BodyFacts.carried(from: saved, into: list, look: DossierRules.text(list)).filter { !sameWords || $0.key == "chest" }
        list += kept
        let words = sameWords ? look : DossierRules.text(list)
        var open = Set(old?.guessed ?? [])
        if !sameWords { open.formIntersection(kept.map(\.key)) }
        // An adult's age that turns up later, on someone who had none or was a child, is nobody's statement until the
        // player confirms it, and one the app guessed stays so whatever is sent for it. A new year of birth counts even
        // while the story has no clock to make an age of it.
        if let old, old.guessed?.contains("age") == true || (!old.saysAdult(old.look, clock) && (saysAdult(words, clock) || (born != nil && born != old.born))) { open.insert("age") }
        if let old, old.readsAsChild(old.look, clock), !readsAsChild(words, clock) { wasChild = true }
        let adult = AdultLooks.isKnownAdult(.init(key: key, look: words, voice: voice, age: age(by: clock),
                                                  ageGuessed: open.contains("age") || ageHidden == true || wasChild == true))
        if !adult {
            list.removeAll { t in
                guard BodyFacts.adultOnly.contains(t.key), !sameWords || t.key == "chest" else { return false }
                if !saved.contains(t), !kept.contains(t) { refused.append(t.key) }
                return true
            }
        }
        if old == nil {
            let new = BodyFacts.missing(traits: list, look: words, voice: voice, key: key, isMember: species != nil,
                                        hasBorn: born != nil, bornAge: age(by: clock), knownAdult: adult)
                .filter { $0.key != "age" || !refused.contains("age") }     // "ancient" was meant as something
            list += new
            open.formUnion(new.map(\.key))
        }
        if sameWords {
            if traits != old?.traits { traits = list }
        } else if list != anchorTraits {
            setAnchor(traits: list)
        }
        if old == nil || old?.guessed != nil || !open.isEmpty { guessed = BodyFacts.keys.filter(open.contains) }
        return refused
    }

    /// Someone gave an age, a decade or a year of birth, and it is an adult's: "woman" says nothing of one born fifteen
    /// years ago.
    private func saysAdult(_ words: String, _ clock: StoryClock?) -> Bool {
        let p = AdultLooks.Person(key: key, look: words, voice: voice, age: age(by: clock))
        return AdultLooks.ageIsKnown(p) && p.facts.stage == .adult
    }
    func readsAsChild(_ words: String, _ clock: StoryClock?) -> Bool {
        AdultLooks.facts(look: words, voice: voice, age: age(by: clock)).stage == .child
    }
    func age(by clock: StoryClock?) -> Int? {
        DossierRules.age(born: born, clock: clock, chapter: firstMet?.chapter ?? 1)
    }
    private var saysAge: Bool { born != nil || AdultLooks.ageIsKnown(.init(key: key, look: look, voice: voice)) }

    /// Whether these say what this look says, but for what the app filled in and they leave out: them with that, or nil.
    func sameWords(as sent: [LookTrait]) -> [LookTrait]? {
        if DossierRules.sameWords(look, DossierRules.text(sent)) { return sent }
        let keys = Set(sent.map(\.key))
        let all = sent + anchorTraits.filter { guessed?.contains($0.key) == true && !keys.contains($0.key) }
        return DossierRules.sameWords(look, DossierRules.text(all)) ? all : nil
    }

    /// Without what the app guessed, for comparing what was really said. The age stays: a shared file's is marked too,
    /// and a version saved before it was marked says the same.
    mutating func dropGuessed() {
        if let g = guessed?.filter({ $0 != "age" }), let t = traits, t.contains(where: { g.contains($0.key) }) {
            let said = t.filter { !g.contains($0.key) }
            // A look written as prose was one trait only while the guesses stood beside it.
            if said.count == 1, said[0].key == "look" { setAnchor(said[0].text) } else { setAnchor(traits: said) }
        }
        guessed = nil
    }

    /// The chest size stays with this story: it isn't in a shared file, nor a difference between two versions.
    mutating func dropChest() {
        if let t = traits, t.contains(where: { BodyFacts.name($0.key) == "chest" }) {
            let rest = t.filter { BodyFacts.name($0.key) != "chest" }
            traits = rest.isEmpty || (rest.count == 1 && rest[0].key == "look") ? nil : rest
        }
        layers = layers?.map { var l = $0; l.sets = l.sets?.filter { BodyFacts.name($0.key) != "chest" }; return l }
    }

    /// The universe's version of a look: what nobody stated in it gives way to what this story has, a hidden age stays
    /// hidden, and its age counts as stated only when this story already had an adult's.
    mutating func keepBody(of mine: VisualEntry, clock: StoryClock?) {
        ageHidden = mine.ageHidden
        guard kind == "character" else { return }
        if mine.wasChild == true || (mine.readsAsChild(mine.look, clock) && !readsAsChild(look, clock)) { wasChild = true }
        let g = guessed ?? []
        let own = mine.anchorTraits.filter { g.contains($0.key) }
        let keys = Set(own.map(\.key))
        if !own.isEmpty { setAnchor(traits: anchorTraits.filter { !keys.contains($0.key) } + own) }
        var open = Set(g).subtracting(keys).union(keys.filter { mine.guessed?.contains($0) == true })
        let had = mine.saysAdult(mine.look, clock)
        if saysAdult(look, clock) || (born != nil && born != mine.born && !had) {
            if had, mine.guessed?.contains("age") != true { open.remove("age") } else { open.insert("age") }
        }
        // The same year of birth that proved nothing here proves nothing from there.
        if born != nil, born == mine.born, mine.guessed?.contains("age") == true { open.insert("age") }
        if !open.isEmpty || guessed != nil || mine.guessed != nil { guessed = BodyFacts.keys.filter(open.contains) }
        if let c = mine.traits?.first(where: { $0.key == "chest" }), !anchorTraits.contains(where: { $0.key == "chest" }) { traits = anchorTraits + [c] }
    }

    /// From someone else's file: every age in it is theirs to claim, not this player's, and a chest size stays out.
    mutating func fromElsewhere() {
        guard kind == "character" else { return }
        dropChest()
        ageHidden = nil
        let says = saysAge
        let g = BodyFacts.keys.filter { ($0 == "age" && says) || guessed?.contains($0) == true }
        guessed = g.isEmpty ? nil : g
    }
}

extension GameSession {
    // MARK: Changes over time (Core/Dossier.swift)

    /// The moment the story is at now: this chapter, at its latest DM turn.
    var storyNow: StoryMoment { StoryMoment(chapter: story.chapter, turn: entries.filter { $0.role == .dm }.count) }

    /// Adds or replaces a change on someone's timeline. A change that needs a sheet of its own gets one.
    func setLayer(_ layer: LookLayer, on key: String, tellDM: Bool = true) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        var list = visualGuide.entries[i].layers ?? []
        let old = list.firstIndex { $0.id == layer.id }
        var l = layer
        if story.inSessionZero == true { l.world = true }
        if let old {
            if list[old].paint != l.paint || list[old].sets != l.sets || list[old].text != l.text || list[old].secret != l.secret {
                l.sheet = nil; deleteSheetFile(list[old].sheet); sheetsTried.remove(key + "#" + l.id)
            }
            list[old] = l
        } else {
            l.id = DossierRules.uniqueID(l.id.isEmpty ? DossierRules.slug(l.label) : l.id, in: list)
            list.append(l)
        }
        visualGuide.entries[i].layers = list
        store.saveVisualGuide(visualGuide, for: story)
        let e = visualGuide.entries[i]
        if tellDM {
            addHostNote("\(e.name)'s timeline now has: \(DossierRules.dmLine(name: e.name, kindName: visualGuide.kind(of: e)?.name, resolved: visualGuide.resolved(e, at: l.start), layers: [l], at: l.start)). Starts \(l.start.label.lowercased()). Narrate them to match.")
        }
        pictures.makeMissingSheets()
    }

    /// Ends a change at a moment (now, by default). One that hadn't started yet is removed.
    func endLayer(_ id: String, on key: String, at m: StoryMoment? = nil) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }), let list = visualGuide.entries[i].layers else { return }
        let gone = list.first { $0.id == id }
        let at = m ?? storyNow
        visualGuide.entries[i].layers = DossierRules.end(list, id: id, at: at)
        if visualGuide.entries[i].layers?.contains(where: { $0.id == id }) != true { deleteSheetFile(gone?.sheet) }
        store.saveVisualGuide(visualGuide, for: story)
        if let gone { addHostNote("\(visualGuide.entries[i].name): \(gone.label) ended \(at.label.lowercased()).") }
    }

    /// The untreated outcome becomes real from now on (a badly set arm heals crooked), as a permanent change.
    func makeLayerPermanent(_ id: String, on key: String, text: String? = nil) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }), let list = visualGuide.entries[i].layers else { return }
        visualGuide.entries[i].layers = DossierRules.becomePermanent(list, id: id, at: storyNow, text: text)
        store.saveVisualGuide(visualGuide, for: story)
        pictures.makeMissingSheets()
    }

    /// Deletes a change that was a mistake, with its sheet.
    func removeLayer(_ id: String, on key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        deleteSheetFile(visualGuide.entries[i].layers?.first { $0.id == id }?.sheet)
        visualGuide.entries[i].layers?.removeAll { $0.id == id }
        if visualGuide.entries[i].layers?.isEmpty == true { visualGuide.entries[i].layers = nil }
        store.saveVisualGuide(visualGuide, for: story)
    }

    /// Sets the in-world year from a chapter on (a time jump). Characters age by their kind's life stages.
    func setClock(year: Int, from chapter: Int? = nil) {
        var clock = visualGuide.clock ?? StoryClock()
        clock.set(year, from: chapter ?? story.chapter)
        visualGuide.clock = clock
        store.saveVisualGuide(visualGuide, for: story)
    }

    /// The host sets a people's card. Members' sheets are painted again with the new marks, and the DM is told.
    func setKindCard(_ key: String, source: String, mustShow: [String], varies: [String: String]) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        var c = visualGuide.entries[i].card ?? KindCard()
        let src = source.trimmingCharacters(in: .whitespacesAndNewlines)
        c.source = src.isEmpty ? nil : src
        let marksChanged = c.mustShow != mustShow   // `varies` isn't on member sheets: no repaint for it
        c.mustShow = mustShow
        c.varies = varies
        visualGuide.entries[i].card = c == KindCard() ? nil : c
        store.saveVisualGuide(visualGuide, for: story)
        let k = visualGuide.entries[i]
        addHostNote("The host set what makes a \(k.name): rules from \(c.source ?? "not said"); every member shows \(mustShow.isEmpty ? "nothing listed" : mustShow.joined(separator: ", ")); members differ in \(varies.isEmpty ? "nothing listed" : varies.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value))" }.joined(separator: "; ")). It's saved and locked. Give every member their own pick of each varying trait with save_looks.")
        if marksChanged { repaintMembers(of: key) }
    }

    /// What "Bring this story up to date" asks the DM for, or nil when the guide has no gaps.
    var backfillNote: String? { LookUpkeep.backfillNote(guide: visualGuide, now: storyNow) }

    /// Asks the DM, at once with Apply now (or with the next move when it can't go now), to fill every gap in
    /// the visual guide in one go. Undo after Apply now takes all of it back.
    func bringUpToDate() {
        guard let note = backfillNote, !hostNotes.contains(note) else { return }
        addHostNote(note)
        if applyNowBlocked == nil { applyNow() } else { notice = "The DM brings the looks up to date with the next move." }
    }

    func deleteSheetFile(_ file: String?) {
        guard let file, file.hasPrefix("sheet-") else { return }
        try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
    }

    /// The host corrected a look for the whole story (not a change in the story): tell the DM, and offer to
    /// redraw the pictures that show it.
    func reimagineLook(key: String, to look: String, offerRedraw offer: Bool = true) {
        let look = look.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let e = visualGuide.entry(key), !look.isEmpty, look != e.look else { return }
        updateLook(key: key, look: look)
        if e.sheet == true { sheetsTried.remove(key); staleSheets.insert(key) }
        addHostNote("The host reimagined \(e.name). Their fixed look is now: \(look). It's saved: don't send it again with save_looks.")
        if e.kind == KindRules.kind, pictures.canMakeSheets, e.sheet == true { pictures.queueSheet(key) }
        repaintMembers(of: key)
        pictures.fixUsers(of: key, was: e.look)
        if offer { offerRedraw(key: key) }
    }

    // MARK: Art style

    /// A new art style, from the host or the DM, and the host is offered a redraw of every picture. Sheets in
    /// the old style would pull scenes back to it, so they're drawn again: at once when the host changed it,
    /// or when the host picks a redraw after the DM changed it.
    func changeStyle(_ style: String, byHost: Bool) {
        let style = style.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !style.isEmpty, style != visualGuide.style else { return }
        let first = visualGuide.style.isEmpty
        visualGuide.style = style
        store.saveVisualGuide(visualGuide, for: story)
        if byHost { addHostNote("The host changed the story's art style to: \(style). It's saved.") }
        guard !first else { return }
        if byHost { redrawSheets() }
        offerRedraw(key: nil)
    }

    /// Draws every reference sheet again (after a style change).
    private func redrawSheets() {
        for e in visualGuide.entries where e.sheet == true {
            sheetsTried.remove(e.key)
            staleSheets.insert(e.key)
            if pictures.canMakeSheets { pictures.queueSheet(e.key) }
        }
    }

    // MARK: Redrawing

    /// Puts the redraw card in front of the host, if any kept picture shows what changed.
    func offerRedraw(key: String?) {
        let pics = redrawPictures(key: key)
        let all = LookRules.redraw(pics, from: nil).count
        guard all > 0 else { return }
        let name = key.flatMap { visualGuide.entry($0)?.name }
        let from = story.chapter
        redrawOffer = RedrawOffer(key: key, title: name.map { "\($0)'s new look" } ?? "The new art style",
                                  all: all, from: from, fromCount: LookRules.redraw(pics, from: from).count)
    }

    /// Redraws the kept pictures from a chapter on (nil: all). The old pictures stay: each new one is added to
    /// its turn and chosen, and the old one is a swipe away.
    func redraw(_ offer: RedrawOffer, from chapter: Int?) {
        redrawOffer = nil
        if pictures.heldHere { notice = OnDeviceFeature.pictures.heldNotice; return }
        guard settings.backendKind.isAutomatic, settings.hasBackend else {
            error = "Painting again needs pictures that paint by themselves: On this iPhone, My PC or Free web service (Settings > Pictures)."
            return
        }
        if offer.key == nil, !visualGuide.entries.contains(where: { staleSheets.contains($0.key) }) { redrawSheets() }
        let ids = Set(LookRules.redraw(redrawPictures(key: offer.key), from: chapter))
        for p in illustrations where ids.contains(p.id) {
            pictures.add(PendingArt(chapter: p.chapter, turn: p.turn, scene: p.sceneLine, redraw: true))
        }
        tell("Painting \(ids.count) picture\(ids.count == 1 ? "" : "s"), \(redrawEstimate(ids.count)). The old ones stay a swipe away.", opens: .painting)
    }

    /// Redraws still on the way.
    var redrawsLeft: Int { artJobs.filter { $0.redraw == true }.count }

    func cancelRedraws() {
        for job in artJobs where job.redraw == true { pictures.cancel(job) }
    }

    /// Whether a picture shows an entry: it's in it, or it's a shared design someone or something in it shows.
    private func shows(_ p: Illustration, _ key: String) -> Bool {
        if p.cast.contains(key) || p.place == key { return true }
        guard visualGuide.entry(key)?.kind == SharedDesignRules.kind else { return false }
        return (p.cast + [p.place].compactMap { $0 }).contains { k in visualGuide.entry(k).map { visualGuide.shows($0, design: key) } ?? false }
    }

    private func redrawPictures(key: String?) -> [LookRules.Picture] {
        illustrations.map { p in
            LookRules.Picture(id: p.id, chapter: p.chapter,
                              shows: key.map { shows(p, $0) } ?? true, chosen: p.chosen)
        }
    }
}

extension GameSession {
    // MARK: A player's own change

    /// A player says how their character looks now. The DM records it: as a change in the story with
    /// change_look (the old look stays for earlier moments), or as a fix to the look as first met with
    /// save_looks, after which the host gets the redraw card.
    func lookFromPlayer(_ id: UUID, _ text: String, changed: Bool) {
        guard let p = party.player(id) else { return }
        let who = p.character.isEmpty ? "\(p.name)'s character" : p.character
        let key = p.characterKey.isEmpty ? "" : " (visual guide key \(p.characterKey))"
        if changed {
            addHostNote("\(p.name) says \(who)\(key) has changed in the story: \(text). Show it in the story where it fits, and record it with change_look in that turn (on_top, swap or replace, and how long it lasts).", typed: true)
        } else {
            addHostNote("\(p.name) wants \(who)\(key) to look like this for the whole story: \(text). Correct their look with save_looks (traits when you can).", typed: true)
            if !p.characterKey.isEmpty { reimagining.insert(p.characterKey) }
        }
        notice = "\(p.name) changed how \(who) looks. The DM adds it with the next turn."
    }
}
