import Foundation

/// The "Body" lines on a character's page: what is known of their body, what is only suggested, and the player's own
/// corrections. The rules are in Core/BodyFacts.swift.
enum BodyPage {
    enum Source {
        case stated       // the story or the player said it
        case guessed      // filled in by the app: nobody said it
        case proposed     // an age to confirm, or what the app fills in next: not saved yet
        case inLook       // the look's own words give it
        case unknown
    }

    struct Row: Hashable, Identifiable {
        var key: String
        var value: String? = nil
        var source: Source
        /// The look's own words and a year of birth are corrected where they're written.
        var canEdit: Bool
        /// An age that counts only once the player says so.
        var canConfirm = false
        var id: String { key }

        var label: String { key == "chest" ? "Chest size" : key.prefix(1).uppercased() + key.dropFirst() }
        var isSuggested: Bool { source == .guessed || source == .proposed }
        var shown: String {
            switch source {
            case .inLook: return "As the look says"
            case .unknown: return "Not said yet"
            default: return value.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? ""
            }
        }
        /// The same in the units the player reads.
        func shown(feet: Bool, pounds: Bool) -> String {
            guard let value, BodyUnits.keys.contains(key) else { return shown }
            var r = self
            r.value = BodyUnits.shown(key, value, imperial: key == "height" ? feet : pounds)
            return r.shown
        }
    }
}

extension VisualGuide {
    /// Whether they are a known adult as first met, which is when their body traits are said.
    private func isKnownAdult(_ e: VisualEntry) -> Bool { AdultLooks.isKnownAdult(person(e, look: pictureLook(e), at: nil)) }

    /// And as they are now too: only then are fitness and chest shown.
    private func isKnownAdult(_ e: VisualEntry, now: StoryMoment) -> Bool {
        isKnownAdult(e) && AdultLooks.isKnownAdult(person(e, look: pictureLook(e, at: now), at: now))
    }

    /// Whether the story has them as a child at any time: as first met, before a correction, or in a change.
    private func wasEverChild(_ e: VisualEntry) -> Bool {
        e.wasChild == true || e.readsAsChild(e.look, clock) || (e.layers ?? []).contains { l in
            ([l.text].compactMap { $0 } + (l.sets ?? [:]).values).contains { AdultLooks.facts(look: $0).stage == .child }
        }
    }

    private static func isAdultAge(_ text: String) -> Bool { AdultLooks.facts(look: text).stage == .adult }

    /// What the app would fill in for what nobody said: the same values every time. A hidden year of birth has no say.
    /// No skin for someone already pictured: the suggestion can't see it, and could contradict it.
    func proposedBody(_ e: VisualEntry, now: StoryMoment) -> [LookTrait] {
        BodyFacts.missing(traits: e.anchorTraits, look: e.look, voice: e.voice, key: e.key, isMember: e.species != nil,
                          hasBorn: e.born != nil, bornAge: e.ageHidden == true ? nil : e.age(by: clock), knownAdult: isKnownAdult(e, now: now))
            .filter { $0.key != "skin" || (e.sheet != true && e.photo == nil && e.referenceImage == nil) }
    }

    /// The lines on a character's page. None for anything else, nor for someone whose look an older story rewrote
    /// whole: their pictures go by those words, not by the traits here.
    func bodyRows(_ key: String, now: StoryMoment) -> [BodyPage.Row] {
        guard let e = entry(key), e.kind == "character", !e.look.isEmpty,
              !(e.layers ?? []).contains(where: { $0.paint == .restated }) else { return [] }
        let animal = SheetSubject.firstSign(e.look) == .animal || SheetSubject.hasAnimalBody(e.look)
        let proposed = proposedBody(e, now: now)
        let adult = !animal && isKnownAdult(e, now: now)
        let keys = animal ? ["age", "height", "weight", "build", "skin"] : BodyFacts.keys.filter { adult || !BodyFacts.adultOnly.contains($0) }
        // An adult's age is never confirmed for someone the story has had as a child, only a child's own. A hidden age
        // stays unproven whatever is confirmed.
        let child = wasEverChild(e)
        func confirms(_ key: String, _ value: String?) -> Bool {
            guard key == "age", !animal, e.ageHidden != true else { return false }
            return !child || value.map { !Self.isAdultAge($0) } ?? false
        }
        return keys.map { k -> BodyPage.Row in
            let guessed = e.guessed?.contains(k) == true
            let source: BodyPage.Source = guessed ? .guessed : .stated
            // A hidden age is told nowhere, so its year of birth isn't either.
            if k == "age", e.ageHidden != true, let n = DossierRules.age(born: e.born, clock: clock, chapter: now.chapter) {
                let years = "\(n) years old"
                return .init(key: k, value: years, source: source, canEdit: false, canConfirm: guessed && confirms(k, years))
            }
            if let t = e.anchorTraits.first(where: { $0.key == k }) {
                return .init(key: k, value: t.text, source: source, canEdit: true, canConfirm: guessed && confirms(k, t.text))
            }
            if BodyFacts.says(k, e.look) { return .init(key: k, source: .inLook, canEdit: false, canConfirm: guessed && confirms(k, nil)) }
            if let t = proposed.first(where: { $0.key == k }) {
                return .init(key: k, value: t.text, source: .proposed, canEdit: true, canConfirm: confirms(k, t.text))
            }
            return .init(key: k, source: .unknown, canEdit: true)
        }
    }

    /// Body traits the player says are so; nothing else of the look changes. Returns why not, or nil when it's done.
    mutating func stateBody(_ said: [LookTrait], for key: String) -> String? {
        guard let i = entries.firstIndex(where: { $0.key == key }) else { return "This can't be changed here." }
        let old = entries[i], keys = Set(said.map(\.key))
        var e = old
        e.setAnchor(traits: old.anchorTraits.filter { !keys.contains($0.key) } + said)
        e.guessed = old.guessed?.filter { !keys.contains($0) }
        // One tap never makes an adult of a child, nor someone whose age can't be told.
        let grows = said.contains { $0.key == "age" && Self.isAdultAge($0.text) }
        if old.readsAsChild(old.look, clock), grows || !e.readsAsChild(e.look, clock) {
            return old.ageHidden == true ? "This can't be changed here."
                : "\(old.name) is a child in this story. Growing up goes under Changes over time."
        }
        // Says no more than that: the change may be a secret, and so may the age.
        if grows, wasEverChild(old), !isKnownAdult(old) { return "This can't be changed here." }
        // Chest and fitness are only ever kept for a known adult. A change for a while (a raven's body) takes nothing away.
        if e.anchorTraits.contains(where: { BodyFacts.adultOnly.contains($0.key) }), !isKnownAdult(e) {
            e.setAnchor(traits: e.anchorTraits.filter { !BodyFacts.adultOnly.contains($0.key) })
            e.guessed = e.guessed?.filter { !BodyFacts.adultOnly.contains($0) }
        }
        entries[i] = e
        return nil
    }

    /// Fills in what nobody said about these characters, marked as guessed: the same values every time. Never an age,
    /// which only the player confirms, nor anything that would make an adult of a child. Their pictures and approvals
    /// stay good, since nothing that was said changed. `anew`: what was filled in before is worked out again too, all
    /// but the skin. Returns whose look was filled in.
    mutating func fillBody(for keys: Set<String>, anew: Bool = false, now: StoryMoment) -> Set<String> {
        var filled: Set<String> = []
        for i in entries.indices where keys.contains(entries[i].key) {
            let old = entries[i]
            let again = Set(anew ? old.guessed ?? [] : []).intersection(["height", "build", "fitness"])
            if old.anchorTraits.contains(where: { again.contains($0.key) }) {
                entries[i].setAnchor(traits: old.anchorTraits.filter { !again.contains($0.key) })
                entries[i].guessed?.removeAll(where: again.contains)
            }
            let new = bodyRows(old.key, now: now).compactMap { r in
                r.source == .proposed && r.key != "age" ? r.value.map { LookTrait(key: r.key, text: $0) } : nil
            }
            guard !new.isEmpty, stateBody(new, for: old.key) == nil else {
                entries[i] = old
                continue
            }
            let open = Set(entries[i].guessed ?? []).union(Set(new.map(\.key)).intersection(entries[i].anchorTraits.map(\.key)))
            entries[i].guessed = BodyFacts.keys.filter(open.contains)
            PictureMarks.follow(from: old.look, in: &entries[i])
            filled.insert(old.key)
        }
        return filled
    }

    /// The player says the age shown is right: the traits it adds to the look, or nil when there's nothing to confirm.
    mutating func confirmAge(for key: String, now: StoryMoment) -> [LookTrait]? {
        guard let i = entries.firstIndex(where: { $0.key == key }),
              bodyRows(key, now: now).contains(where: { $0.canConfirm }) else { return nil }
        if let t = proposedBody(entries[i], now: now).first(where: { $0.key == "age" }) {
            return stateBody([t], for: key) == nil ? [t] : nil
        }
        entries[i].guessed = entries[i].guessed?.filter { $0 != "age" }
        return []
    }
}

extension GameSession {
    /// The player corrects one body trait. Returns why it wasn't saved, or nil when it was.
    func setBody(_ trait: String, to value: String, for key: String) -> String? {
        guard visualGuide.bodyRows(key, now: storyNow).contains(where: { $0.key == trait && $0.canEdit }) else { return "This can't be changed here." }
        guard let text = BodyFacts.checked(trait, value) else { return BodyFacts.hint(trait) }
        // The chest has its own line, for known adults only.
        guard trait == "chest" || BodyFacts.plain(text) == text else { return BodyFacts.hint(trait) }
        let said = [LookTrait(key: trait, text: text)]
        if let problem = visualGuide.stateBody(said, for: key) { return problem }
        keepBody([(key, said)])
        return nil
    }

    /// Returns whether the look changed: confirming an age it already had changes no words.
    func confirmAge(for key: String) -> Bool {
        guard let said = visualGuide.confirmAge(for: key, now: storyNow) else { return false }
        keepBody([(key, said)])
        return !said.isEmpty
    }

    /// When a story opens, or its looks are put back or updated: characters from before the app filled in body traits get theirs. The DM isn't told: what
    /// the story says of them later still counts for more. Those already filled in aren't read again.
    func fillBodies() {
        let open = visualGuide.entries.filter { e in
            let has = Set((e.traits ?? []).map(\.key))
            return e.kind == "character" && !(e.guessed != nil && has.contains("height") && has.contains("build"))
        }
        if fillBody(for: Set(open.map(\.key))) { store.saveVisualGuide(visualGuide, for: story) }
    }

    /// Not while the DM writes, whose turn may still be put back, nor for someone whose sheet is being painted or
    /// compared. A sheet that failed stays failed: nothing that was said changed. Returns whether anything was filled in.
    private func fillBody(for keys: Set<String>, anew: Bool = false) -> Bool {
        guard onItsWay == nil else { return false }
        let busy = Set(artJobs.compactMap(\.key)).union(sheetDrafts.keys)
        let failed = failedSheets.filter { failedSheet($0.key, layer: $0.layer) != nil }
        let filled = visualGuide.fillBody(for: keys.subtracting(busy), anew: anew, now: storyNow)
        for f in failed where filled.contains(f.key) { noteFailedSheet(f.key, layer: f.layer) }
        return !filled.isEmpty
    }

    /// Saves it, with what can be filled in now that it's known, and tells the DM what was said, in one note. The chest
    /// is for their own sheet only, so the DM isn't told.
    private func keepBody(_ changed: [(key: String, said: [LookTrait])]) {
        guard !changed.isEmpty else { return }
        // An age, a gender or a build can make another height or fitness likely.
        for c in changed { _ = fillBody(for: [c.key], anew: c.said.contains { ["age", "gender", "build"].contains($0.key) }) }
        store.saveVisualGuide(visualGuide, for: story)
        let told = changed.compactMap { c -> String? in
            let facts = c.said.filter { $0.key != "chest" }.map { "\($0.key): \($0.text)" }
            guard !facts.isEmpty, let name = visualGuide.entry(c.key)?.name else { return nil }
            return "\(name)'s body: \(facts.joined(separator: "; "))."
        }
        guard !told.isEmpty else { return }
        addHostNote("The host set these about \(told.joined(separator: " ")) It's saved: don't send it again with save_looks.")
    }
}
