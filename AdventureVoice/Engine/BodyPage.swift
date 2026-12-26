import Foundation

/// The "Body" lines on a character's page: what is known of their body, what is only suggested, and the player's own
/// corrections. The rules are in Core/BodyFacts.swift.
enum BodyPage {
    enum Source {
        case stated       // the story or the player said it
        case guessed      // filled in and already painted, but nobody said it
        case proposed     // what the app would fill in: not saved, and no picture shows it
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
    }
}

extension VisualGuide {
    /// Whether they are a known adult as first met, which is when their body traits are said.
    private func isKnownAdult(_ e: VisualEntry) -> Bool {
        AdultLooks.isKnownAdult(person(e, look: pictureLook(e), at: nil))
    }

    /// The traits before any change: the look as first met, or an older story's latest whole rewrite of it.
    private func bodyTraits(_ e: VisualEntry, now: StoryMoment) -> [LookTrait] {
        let rewrite = (e.layers ?? []).filter { $0.paint == .restated && $0.secret != true && $0.applies(at: now) }
            .max { $0.start < $1.start }?.text
        return rewrite.map { DossierRules.restated($0, over: e.anchorTraits) } ?? e.anchorTraits
    }

    /// What the app would fill in for what nobody said: the same values every time.
    func proposedBody(_ e: VisualEntry, now: StoryMoment) -> [LookTrait] {
        let traits = bodyTraits(e, now: now)
        return BodyFacts.missing(traits: traits, look: DossierRules.text(traits), voice: e.voice, key: e.key, isMember: e.species != nil,
                                 hasBorn: e.born != nil, bornAge: e.age(by: clock), knownAdult: isKnownAdult(e))
    }

    /// The lines on a character's page; none for anything else.
    func bodyRows(_ key: String, now: StoryMoment) -> [BodyPage.Row] {
        guard let e = entry(key), e.kind == "character", !e.look.isEmpty else { return [] }
        let traits = bodyTraits(e, now: now), look = DossierRules.text(traits)
        let animal = SheetSubject.firstSign(look) == .animal || SheetSubject.hasAnimalBody(look)
        let proposed = proposedBody(e, now: now)
        let adult = !animal && isKnownAdult(e)
        let keys = animal ? ["age", "height", "build", "skin"] : BodyFacts.keys.filter { adult || !BodyFacts.adultOnly.contains($0) }
        // An adult's age is never confirmed for someone first met as a child, only a child's own.
        let child = e.stage(e.look, clock) == .child
        func confirms(_ key: String, _ value: String?) -> Bool {
            guard key == "age", !animal, e.wasChild != true else { return false }
            return !child || value.map { !Self.isAdultAge($0) } ?? false
        }
        return keys.map { k -> BodyPage.Row in
            let guessed = e.guessed?.contains(k) == true
            let source: BodyPage.Source = guessed ? .guessed : .stated
            // A hidden age is told nowhere, so its year of birth isn't either.
            if k == "age", e.ageHidden != true, let n = DossierRules.age(born: e.born, clock: clock, chapter: now.chapter) {
                return .init(key: k, value: "\(n) years old", source: source, canEdit: false, canConfirm: guessed && confirms(k, "\(n) years old"))
            }
            if let t = traits.first(where: { $0.key == k }) {
                return .init(key: k, value: t.text, source: source, canEdit: true, canConfirm: guessed && confirms(k, t.text))
            }
            if BodyFacts.says(k, look) { return .init(key: k, source: .inLook, canEdit: false, canConfirm: guessed && confirms(k, nil)) }
            if let t = proposed.first(where: { $0.key == k }) {
                return .init(key: k, value: t.text, source: .proposed, canEdit: true, canConfirm: confirms(k, t.text))
            }
            return .init(key: k, source: .unknown, canEdit: true)
        }
    }

    private static func isAdultAge(_ text: String) -> Bool { AdultLooks.facts(look: text).stage == .adult }

    /// Body traits the player says are so; nothing else of the look changes. Returns why not, or nil when it's done.
    mutating func stateBody(_ said: [LookTrait], for key: String) -> String? {
        guard let i = entries.firstIndex(where: { $0.key == key }) else { return "This can't be changed here." }
        let old = entries[i], keys = Set(said.map(\.key))
        var e = old
        e.setAnchor(traits: old.anchorTraits.filter { !keys.contains($0.key) } + said)
        e.guessed = old.guessed?.filter { !keys.contains($0) }
        // One tap never makes an adult of a child.
        if old.stage(old.look, clock) == .child,
           e.stage(e.look, clock) == .adult || said.contains(where: { $0.key == "age" && Self.isAdultAge($0.text) }) {
            return "\(old.name) is a child in this story. Growing up goes under Changes over time."
        }
        // Chest and fitness are only ever kept for a known adult.
        if e.anchorTraits.contains(where: { BodyFacts.adultOnly.contains($0.key) }), !isKnownAdult(e) {
            e.setAnchor(traits: e.anchorTraits.filter { !BodyFacts.adultOnly.contains($0.key) })
            e.guessed = e.guessed?.filter { !BodyFacts.adultOnly.contains($0) }
        }
        entries[i] = e
        return nil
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
        let said = [LookTrait(key: trait, text: text)]
        if let problem = visualGuide.stateBody(said, for: key) { return problem }
        keepBody(said, of: key)
        return nil
    }

    /// "Use these": what the app proposed becomes what the player says. The age is confirmed by itself.
    func useSuggestedBody(for key: String) {
        guard let e = visualGuide.entry(key) else { return }
        let new = visualGuide.proposedBody(e, now: storyNow).filter { $0.key != "age" }
        guard !new.isEmpty, visualGuide.stateBody(new, for: key) == nil else { return }
        keepBody(new, of: key)
    }

    func confirmAge(for key: String) {
        guard let said = visualGuide.confirmAge(for: key, now: storyNow) else { return }
        keepBody(said, of: key)
    }

    /// Saves it and tells the DM. The chest is for their own sheet only, so the DM isn't told.
    private func keepBody(_ said: [LookTrait], of key: String) {
        store.saveVisualGuide(visualGuide, for: story)
        let told = said.filter { $0.key != "chest" }.map { "\($0.key): \($0.text)" }
        guard !told.isEmpty, let name = visualGuide.entry(key)?.name else { return }
        addHostNote("The host set these about \(name)'s body: \(told.joined(separator: "; ")). It's saved: don't send it again with save_looks.")
    }
}
