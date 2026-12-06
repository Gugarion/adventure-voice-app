import CoreGraphics
import Foundation

/// The host's choice after a look or the art style changed: redraw the pictures that show it, all of them or
/// from a chapter on, or leave them. Only the host's phone has a GameSession, so it's host-only; a player's
/// change (a photo from their phone) brings the card up there.
struct RedrawOffer: Identifiable, Equatable {
    let id = UUID()
    var key: String?                    // the visual guide entry; nil for the art style
    var title: String                   // "Mira's new look", "The new art style"
    var all: Int                        // kept pictures that show it
    var from: Int                       // the chapter for "from chapter N on"
    var fromCount: Int                  // kept pictures from that chapter on
}

extension VisualEntry {
    /// The look changed in the story from `chapter` on: the current look and its reference picture become an
    /// earlier look, kept for pictures of earlier chapters. A second change in the same chapter replaces it.
    mutating func change(to newLook: String, why: String?, in chapter: Int) {
        let start = since ?? 1
        if chapter > start {
            let old = LookEra(from: start, look: look, referenceImage: referenceImage, sheet: sheet, why: why, shares: shares)
            earlier = LookRules.archive(current: old, since: since, into: earlier ?? [], changingIn: chapter)
            since = chapter
            referenceImage = nil
            sheet = nil
        }
        look = newLook
    }
}

extension GameSession {
    // MARK: Looks over time

    /// The look changed in the story from this chapter on (the host or a player said so in the Looks screen).
    func changeLook(key: String, to look: String, why: String) {
        let look = look.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }), !look.isEmpty,
              look != visualGuide.entries[i].look else { return }
        let hadSheet = visualGuide.entries[i].sheet == true
        let was = visualGuide.entries[i].look
        visualGuide.entries[i].change(to: look, why: why.isEmpty ? nil : why, in: story.chapter)
        let e = visualGuide.entries[i]
        if e.kind != SharedDesignRules.kind, hadSheet || e.referenceImage == nil { sheetsTried.remove(key); staleSheets.insert(key) }
        store.saveVisualGuide(visualGuide, for: story)
        addHostNote("\(e.name)'s look changed in the story from chapter \(story.chapter)\(why.isEmpty ? "" : " (\(why))"). Their fixed look is now: \(look). Use exactly this look for \(e.name) whenever you save the visual guide.")
        if canMakeSheets, e.kind != SharedDesignRules.kind { queueSheet(key) }
        repaintMembers(of: key)
        fixUsers(of: key, was: was)
    }

    /// The host corrected a look for the whole story (not a change in the story): tell the DM, and offer to
    /// redraw the pictures that show it.
    func reimagineLook(key: String, to look: String) {
        let look = look.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let e = visualGuide.entry(key), !look.isEmpty, look != e.look else { return }
        updateLook(key: key, look: look)
        if e.sheet == true { sheetsTried.remove(key); staleSheets.insert(key) }
        addHostNote("The host reimagined \(e.name). Their fixed look is now: \(look). Use exactly this look for \(e.name) whenever you save the visual guide.")
        if e.kind == KindRules.kind, canMakeSheets, e.sheet == true { queueSheet(key) }
        repaintMembers(of: key)
        fixUsers(of: key, was: e.look)
        offerRedraw(key: key)
    }

    /// Forgets an earlier look (it was a mistake). Pictures of its chapters use the next look.
    func removeEarlierLook(key: String, at index: Int) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }),
              var list = visualGuide.entries[i].earlier, list.indices.contains(index) else { return }
        list.remove(at: index)
        visualGuide.entries[i].earlier = list.isEmpty ? nil : list
        if list.isEmpty { visualGuide.entries[i].since = nil }
        store.saveVisualGuide(visualGuide, for: story)
    }

    /// The sheet of the look before the current one, so a changed look is drawn as clearly the same one.
    func earlierSheet(_ e: VisualEntry) -> CGImage? {
        guard e.since != nil, let file = e.earlier?.last?.referenceImage else { return nil }
        return ImageFiles.cgImage(at: store.imageURL(file, story: story))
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
        if byHost { addHostNote("The host changed the story's art style to: \(style). Use exactly this style whenever you save the visual guide.") }
        guard !first else { return }
        if byHost { redrawSheets() }
        offerRedraw(key: nil)
    }

    /// Draws every reference sheet again (after a style change).
    private func redrawSheets() {
        for e in visualGuide.entries where e.sheet == true {
            sheetsTried.remove(e.key)
            staleSheets.insert(e.key)
            if canMakeSheets { queueSheet(e.key) }
        }
    }

    // MARK: Redrawing

    /// Puts the redraw card in front of the host, if any kept picture shows what changed.
    func offerRedraw(key: String?) {
        let pics = redrawPictures(key: key)
        let all = LookRules.redraw(pics, from: nil).count
        guard all > 0 else { return }
        let name = key.flatMap { visualGuide.entry($0)?.name }
        let from = key.flatMap { visualGuide.entry($0)?.since } ?? story.chapter
        redrawOffer = RedrawOffer(key: key, title: name.map { "\($0)'s new look" } ?? "The new art style",
                                  all: all, from: from, fromCount: LookRules.redraw(pics, from: from).count)
    }

    /// Redraws the kept pictures from a chapter on (nil: all). The old pictures stay: each new one is added to
    /// its turn and chosen, and the old one is a swipe away.
    func redraw(_ offer: RedrawOffer, from chapter: Int?) {
        redrawOffer = nil
        guard settings.backendKind.isAutomatic, settings.backend != nil else {
            error = "Painting again needs pictures that paint by themselves: On this iPhone, My PC or Free web service (Settings > Pictures)."
            return
        }
        if offer.key == nil, !visualGuide.entries.contains(where: { staleSheets.contains($0.key) }) { redrawSheets() }
        let ids = Set(LookRules.redraw(redrawPictures(key: offer.key), from: chapter))
        for p in illustrations where ids.contains(p.id) {
            addArt(PendingArt(chapter: p.chapter, turn: p.turn, scene: p.sceneLine, redraw: true))
        }
        notice = "Painting \(ids.count) picture\(ids.count == 1 ? "" : "s"), \(redrawEstimate(ids.count)). The old ones stay a swipe away."
    }

    /// Redraws still on the way.
    var redrawsLeft: Int { artJobs.filter { $0.redraw == true }.count }

    func cancelRedraws() {
        for job in artJobs where job.redraw == true { cancelArt(job) }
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

    /// A player says how their character looks now. The DM writes it into the visual guide: as a change in
    /// the story (the old look stays for earlier pictures), or as a fix for the whole story, after which the
    /// host gets the redraw card.
    func lookFromPlayer(_ id: UUID, _ text: String, changed: Bool) {
        guard let p = party.player(id) else { return }
        let who = p.character.isEmpty ? "\(p.name)'s character" : p.character
        let key = p.characterKey.isEmpty ? "" : " (visual guide key \(p.characterKey))"
        if changed {
            addHostNote("\(p.name) says \(who)\(key) has changed in the story: \(text). Show it in the story where it fits, and save the visual guide with the new look and `changed` set.")
        } else {
            addHostNote("\(p.name) wants \(who)\(key) to look like this for the whole story: \(text). Save the visual guide with the corrected look, without `changed`.")
            if !p.characterKey.isEmpty { reimagining.insert(p.characterKey) }
        }
        notice = "\(p.name) changed how \(who) looks. The DM adds it with the next turn."
    }
}
