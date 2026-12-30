import Foundation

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
        for i in visualGuide.entries.indices { visualGuide.entries[i].calendarChanged(from: visualGuide.clock, to: clock) }
        visualGuide.clock = clock
        store.saveVisualGuide(visualGuide, for: story)
    }

    /// The host sets a people's card. The DM is told, and the host is asked whether members' sheets are
    /// painted again with the new marks.
    func setKindCard(_ key: String, source: String, mustShow: [String], varies: [String: String]) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        let src = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let had = visualGuide.entries[i].card?.mustShow ?? []
        let marksChanged = had != mustShow   // `varies` isn't on member sheets: no repaint for it
        visualGuide.entries[i].setCardByHost(source: src.isEmpty ? nil : src, mustShow: mustShow, varies: varies)
        store.saveVisualGuide(visualGuide, for: story)
        let k = visualGuide.entries[i]
        addHostNote("The host set what makes a \(k.name): rules from \(src.isEmpty ? "not said" : src); every member shows \(mustShow.isEmpty ? "nothing listed" : mustShow.joined(separator: ", ")); members differ in \(varies.isEmpty ? "nothing listed" : varies.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value))" }.joined(separator: "; ")). It's saved and locked. Give every member their own pick of each varying trait with save_looks.")
        if marksChanged { kindChanged(key, marks: mustShow.contains { !had.contains($0) }) }
    }

    func deleteSheetFile(_ file: String?) {
        guard let file, file.hasPrefix("sheet-") else { return }
        try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
    }

    /// The host described a look anew for the whole story (not a change in the story): tell the DM, and offer to
    /// redraw the pictures that show it. `placed`: the line each word of no certain place goes to. `asked`: the words are
    /// a model's, which the host asked for.
    func reimagineLook(key: String, to look: String, placed: [String: String] = [:], asked: Bool = false, offerRedraw offer: Bool = true) {
        guard let e = visualGuide.entry(key), describeLook(key, look, placed: placed, asked: asked), let new = visualGuide.entry(key) else { return }
        addHostNote("The host reimagined \(e.name). Their fixed look is now: \(new.look). It's saved: don't send it again with save_looks.")
        guard e.pictureHash != new.pictureHash else { return }
        if e.sheet == true { sheetsTried.remove(key); staleSheets.insert(key) }
        if e.kind == KindRules.kind, pictures.canMakeSheets, e.sheet == true { pictures.queueSheet(key) }
        kindChanged(key)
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
            addHostNote("\(p.name) wants \(who)\(key) to look like this for the whole story: \(text). Correct their look with save_looks, `player_asked` true.", typed: true)
            if !p.characterKey.isEmpty { reimagining.insert(p.characterKey) }
        }
        notice = "\(p.name) changed how \(who) looks. The DM adds it with the next turn."
    }
}
