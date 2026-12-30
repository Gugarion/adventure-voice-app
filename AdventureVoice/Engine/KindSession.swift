import Foundation

// Made-up peoples and species (KindRules). The player owns a kind's look: they can rewrite it in Looks and
// give it a picture of their own. Members' reference sheets are painted from the kind's look in words (not its
// picture: KindRules.memberSheetPrompt), so when the look changes, the host is asked whether to paint their sheets again.
extension GameSession {
    /// File names of pictures the player gave a kind (kept with the story, deleted when replaced).
    static let kindPicturePrefix = "kind-"

    /// A picture from the player for a kind: it becomes the kind's reference. Members keep their sheets: they're
    /// painted from the kind's look, not its picture.
    func setKindPicture(_ jpeg: Data, for key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        let file = Self.kindPicturePrefix + UUID().uuidString + ".jpg"
        let url = store.imageURL(file, story: story)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try jpeg.write(to: url, options: .atomic) } catch {
            self.error = "Couldn't keep that picture: \(error.localizedDescription)"
            return
        }
        deleteKindPicture(visualGuide.entries[i].referenceImage)
        visualGuide.entries[i].referenceImage = file
        visualGuide.entries[i].sheet = false
        staleSheets.remove(key)
        store.saveVisualGuide(visualGuide, for: story)
    }

    /// Deletes a picture the player gave a kind, when it's replaced.
    func deleteKindPicture(_ file: String?) {
        guard let file, file.hasPrefix(Self.kindPicturePrefix) else { return }
        try? FileManager.default.removeItem(at: store.imageURL(file, story: story))
    }

    /// The player changed how a kind looks: the DM is told, members without a picture get their first sheet, and the
    /// host is asked before the others are painted again.
    /// `marks`: a must-show mark was added, which the line-up doesn't show yet.
    func kindChanged(_ key: String, marks: Bool = false) {
        guard let k = visualGuide.entry(key), k.kind == KindRules.kind else { return }
        let members = visualGuide.entries.filter { $0.species == key && $0.key != key }
        for m in members where m.referenceImage == nil {
            sheetsTried.remove(m.key)
            if pictures.canMakeSheets { pictures.queueSheet(m.key) }
        }
        if !members.isEmpty {
            addHostNote("The player set how the \(k.name) look: \(k.look). Every \(k.name) is painted with this. It's saved and locked. Describe only what's individual in each member's own look, with their own pick of each varying trait.")
        }
        offerRepaint(of: key, marks: marks)
    }

    // MARK: Painting a people again

    /// Everyone of a people with a painted sheet (nil: every character with one). A photo or a picture the host
    /// picked is no painted sheet.
    func membersToRepaint(of key: String?) -> [String] {
        visualGuide.entries.filter { e in
            guard e.sheet == true, e.referenceImage != nil else { return false }
            return key.map { e.species == $0 && e.key != $0 } ?? (e.kind == "character")
        }.map(\.key)
    }

    /// The same, only those the host may see: a question or a new sheet to compare names them. A hidden member's
    /// sheet stays as it is until the host knows them and paints it again.
    private func seenToRepaint(of key: String?) -> [String] {
        let seen = Set(hostLooks.map(\.key))
        return membersToRepaint(of: key).filter(seen.contains)
    }

    /// The people has a line-up painted from an earlier look (`any`: from whatever look). One the host approved stays.
    private func hasOldLineup(_ key: String, any: Bool = false) -> Bool {
        guard pictures.paintsPlates, let e = visualGuide.entry(key), e.kind == KindRules.kind, e.sheet != true,
              PlateRules.autoRole(for: e, guide: visualGuide.entries, world: world) == .lineup,
              let file = PlateRules.plate(.lineup, of: e)?.file, any || PlateRules.usable(.lineup, of: e) == nil else { return false }
        return !PictureMarks.guards(file, of: e) && !PictureMarks.guards(e.referenceImage, of: e)
            && !(e.referenceImage?.hasPrefix(Self.kindPicturePrefix) ?? false)
    }

    /// Asks the host whether a people's sheets are painted again. `differs`: the traits that now vary. One offer per
    /// people: a later change takes the place of the earlier one. `only`: just these members have an old sheet.
    /// Kept whatever paints now; the card shows while the painter can make sheets. `before`: the guide before the
    /// change. When the words are back to what they were at the first change and no sheet is new, nothing is asked.
    func offerRepaint(of key: String, differs: [String] = [], marks: Bool = false, only: [String]? = nil, before: VisualGuide? = nil) {
        guard let k = visualGuide.entry(key), k.kind == KindRules.kind, hostLooks.contains(where: { $0.key == key }) else { return }
        let earlier = repaintOffers.first { $0.key == key }
        let was = before.flatMap { earlier == nil ? Self.painted(key, in: $0) : earlier?.before }
        if earlier != nil, let was, was == Self.painted(key, in: visualGuide) {
            repaintOffers.removeAll { $0.key == key }
            return
        }
        let members = seenToRepaint(of: key).filter { only?.contains($0) ?? true }
        let lineup = hasOldLineup(key, any: marks || earlier?.lineup == true)
        repaintOffers.removeAll { $0.key == key }
        guard !members.isEmpty || lineup else { return }
        let title = differs.isEmpty ? "The look of \(k.name) has changed." : "\(k.name) now differ in \(differs.joined(separator: " and "))."
        repaintOffers.append(RepaintOffer(key: key, title: title, members: members.count, lineup: lineup, only: only, before: was))
    }

    /// A line-up came in that shows an earlier look: it's asked about, with whichever members still wait for an answer.
    func offerLateLineup(of key: String) {
        if let waiting = repaintOffers.first(where: { $0.key == key }) { offerRepaint(of: key, only: waiting.only) }
        else { offerRepaint(of: key, only: []) }
    }

    /// A people's shared words and the files of its members' sheets and line-up.
    private static func painted(_ key: String, in guide: VisualGuide) -> [String]? {
        guard let k = guide.entry(key) else { return nil }
        let members = guide.entries.filter { $0.species == key && $0.key != key && $0.sheet == true }
        return [k.look] + (k.card?.mustShow ?? []) + members.map { "\($0.key): \($0.referenceImage ?? "")" }
            + ["line-up: \(PlateRules.plate(.lineup, of: k)?.file ?? "")"]
    }

    /// Asks about members who got their own pick of a trait their people no longer share. An offer for the whole
    /// people that still waits covers them.
    private func offerRepaint(ofMembers keys: [String], of kind: String) {
        let earlier = repaintOffers.first { $0.key == kind }
        if let i = repaintOffers.firstIndex(where: { $0.key == kind }), repaintOffers[i].only == nil {
            repaintOffers[i].before = nil   // it's about more than the people's words now
            return
        }
        let all = seenToRepaint(of: kind).filter { keys.contains($0) || earlier?.only?.contains($0) == true }
        let names = all.compactMap { visualGuide.entry($0)?.name }
        guard !all.isEmpty else { return }
        let title = names.count == 1 ? "\(names[0]) has a look of their own now."
                                     : "\(names.joined(separator: ", ")) have looks of their own now."
        repaintOffers.removeAll { $0.key == kind }
        repaintOffers.append(RepaintOffer(key: kind, title: title, members: all.count, lineup: earlier?.lineup ?? false, only: all))
    }

    /// Peoples whose shared look or must-show marks aren't the same in both guides.
    static func changedPeoples(_ a: VisualGuide, _ b: VisualGuide) -> Set<String> {
        func shared(_ g: VisualGuide) -> [String: [String]] {
            Dictionary(g.entries.filter { $0.kind == KindRules.kind }.map { ($0.key, [$0.look] + ($0.card?.mustShow ?? [])) }) { x, _ in x }
        }
        let x = shared(a), y = shared(b)
        return Set(x.keys).union(y.keys).filter { x[$0] != y[$0] }
    }

    /// After a new guide: one offer per people whose shared look changed. `only`: the members it may ask about.
    func offerRepaints(since before: VisualGuide, only: ((VisualEntry) -> Bool)? = nil) {
        let changed = Self.changedPeoples(before, visualGuide)
        for k in visualGuide.entries where changed.contains(k.key) {
            guard let old = before.entry(k.key) else { continue }
            let known = old.card?.moved ?? [], had = old.card?.mustShow ?? []
            let keys: [String]? = only.map { may in visualGuide.entries.filter(may).map(\.key) }
            offerRepaint(of: k.key, differs: Set((k.card?.moved ?? []).filter { !known.contains($0) }.map(\.trait)).sorted(),
                         marks: (k.card?.mustShow ?? []).contains { !had.contains($0) }, only: keys, before: before)
        }
    }

    /// Changed members whose sheets wait for the host's yes: their people's shared look changed in the same save, or
    /// all that's new is their own pick of a trait it no longer shares. By people. One the host can't see yet isn't
    /// asked about: it's painted at once, like any other change.
    func membersToAsk(_ keys: [String], from before: VisualGuide, to guide: VisualGuide) -> [String: [String]] {
        let changed = Self.changedPeoples(before, guide)
        let seen = Set(hostLooks.map(\.key))
        var out: [String: [String]] = [:]
        for key in keys where seen.contains(key) {
            guard let e = guide.entry(key), let old = before.entry(key), e.sheet == true, e.referenceImage != nil,
                  let kind = e.species, kind != key, old.species == kind, old.shares == e.shares,
                  let k = guide.entry(kind), k.kind == KindRules.kind, before.entry(kind) != nil else { continue }
            let moved = (k.card?.moved ?? []).filter { $0.from != .varies }.map(\.trait)
            let new = Set(e.traits).symmetricDifference(old.traits).map(\.key)
            let isPick = !new.isEmpty && new.allSatisfy { line in moved.contains { KindSplit.samePart($0, line) } }
            if changed.contains(kind) || isPick { out[kind, default: []].append(key) }
        }
        return out
    }

    func offerRepaints(ofMembers asked: [String: [String]]) {
        for (kind, keys) in asked.sorted(by: { $0.key < $1.key }) { offerRepaint(ofMembers: keys, of: kind) }
    }

    /// The guide goes back to an earlier one: offers about what's undone go, and `offers`, from that time, come back.
    /// `keep`: peoples whose offer stays as it is now.
    func takeBackOffers(from now: VisualGuide, to then: VisualGuide, offers: [RepaintOffer], keep: Set<String> = []) {
        let changed = Self.changedPeoples(now, then)
        func isUndone(_ o: RepaintOffer) -> Bool {
            if keep.contains(o.key) { return false }
            return changed.contains(o.key) || (o.only ?? []).contains { now.entry($0)?.traits != then.entry($0)?.traits }
        }
        let gone = Set((repaintOffers + offers).filter(isUndone).map(\.key))
        repaintOffers = repaintOffers.filter { !gone.contains($0.key) } + offers.filter { gone.contains($0.key) }
    }

    /// The host said yes: whoever has a painted sheet now gets a new one to compare, and an old line-up is replaced.
    func repaint(_ offer: RepaintOffer) {
        guard canRepaintNow() else { return }
        repaintOffers.removeAll { $0.key == offer.key }
        reviewUndo?.repainted.insert(offer.key)
        repaintAsDrafts((hasOldLineup(offer.key, any: offer.lineup) ? [offer.key] : [])
                        + seenToRepaint(of: offer.key).filter { offer.only?.contains($0) ?? true })
    }

    /// Says why when sheets can't be painted now.
    private func canRepaintNow() -> Bool {
        if pictures.heldHere { notice = OnDeviceFeature.pictures.heldNotice; return false }
        guard pictures.canMakeSheets else {
            error = "Reference sheets can't be painted with the pictures setting you have now."
            return false
        }
        return true
    }

    /// What "Paint everyone again" paints: one people's line-up and members, or (nil) every people's and every
    /// character. Only looks the host may see: they compare each new sheet, and its name would give a secret away.
    func everyoneToRepaint(of key: String?) -> (lineups: [String], sheets: [String]) {
        let seen = Set(hostLooks.map(\.key))
        let peoples = key.map { [$0] } ?? visualGuide.entries.filter { $0.kind == KindRules.kind && seen.contains($0.key) }.map(\.key)
        return (peoples.filter { hasOldLineup($0, any: true) }, seenToRepaint(of: key))
    }

    /// The host asked for it and said yes to the time. Offers it covers are answered with it.
    func repaintEveryone(of key: String?) {
        guard canRepaintNow() else { return }
        let all = everyoneToRepaint(of: key), keys = all.lineups + all.sheets
        let covered = repaintOffers.filter { o in
            (key == nil || o.key == key) && (!o.lineup || keys.contains(o.key))
                && seenToRepaint(of: o.key).allSatisfy { o.only?.contains($0) == false || keys.contains($0) }
        }.map(\.key)
        repaintOffers.removeAll { covered.contains($0.key) }
        reviewUndo?.repainted.formUnion(covered + all.lineups + all.sheets.compactMap { visualGuide.entry($0)?.species })
        repaintAsDrafts(keys)
    }

    /// Each new sheet is a draft: the old one stays in use until the host keeps the new one. A sheet with a fix the
    /// host hasn't compared yet is painted after that.
    func repaintAsDrafts(_ keys: [String]) {
        guard !keys.isEmpty else { return }
        let now = keys.filter { pictures.repaintSheet($0) }.count, later = keys.count - now
        let wait = later == 0 ? "" : later == 1
            ? "1 sheet has a fix to compare first in the Codex's Looks, and is painted again after that."
            : "\(later) sheets have fixes to compare first in the Codex's Looks, and are painted again after that."
        if now == 0 { tell(wait, opens: .looks); return }
        tell("Painting \(now) sheet\(now == 1 ? "" : "s"), \(redrawEstimate(now))." + (wait.isEmpty ? "" : " " + wait), opens: .painting)
    }
}

extension GameSession {
    /// The player ties a character to a kind (or unties it with nil). A painted sheet is painted again.
    func setKind(_ kindKey: String?, for key: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }), visualGuide.entries[i].species != kindKey else { return }
        visualGuide.entries[i].species = kindKey
        let e = visualGuide.entries[i]
        store.saveVisualGuide(visualGuide, for: story)
        if e.sheet == true || e.referenceImage == nil {
            sheetsTried.remove(key)
            staleSheets.insert(key)
            if pictures.canMakeSheets { pictures.queueSheet(key) }
        }
        let kind = kindKey.flatMap { visualGuide.entry($0) }
        addHostNote(kind.map { "The player made \(e.name) one of the \($0.name) (species key \($0.key)). It's saved." }
                    ?? "The player says \(e.name) isn't one of a made-up kind. Leave their `species` out.")
    }

    /// A new people or species the player names, with this character as its first member. Its look is
    /// written next (by the player in Looks, or by the DM on its next save).
    func newKind(named name: String, for key: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var kindKey = KindRules.key(for: name)
        while visualGuide.entry(kindKey) != nil { kindKey += "-2" }
        visualGuide.entries.append(VisualEntry(key: kindKey, kind: KindRules.kind, name: name, look: ""))
        store.saveVisualGuide(visualGuide, for: story)
        addHostNote("The player added a made-up kind, \(name) (species key \(kindKey)). Write what every \(name) shares in its look, with its must_show, varies and source, with save_looks to match the story, unless the player already has.")
        setKind(kindKey, for: key)
    }
}
