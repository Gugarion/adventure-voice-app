import Foundation

/// The lines on a character's page: one per fact of their look, with who said it, and the player's own corrections.
/// The rules are in Engine/LookRecord.swift and Core/BodyFacts.swift.
enum LookPage {
    enum Source {
        case stated         // the story or the player said it
        case guessed        // filled in by the app: nobody said it
        case unconfirmed    // an age that counts only once the player says so
        case unknown
    }

    struct Row: Hashable, Identifiable {
        var key: String
        var value: String? = nil
        var source: Source
        /// An age worked out from a year of birth is corrected where that is written.
        var canEdit: Bool
        var canConfirm = false
        var id: String { key }

        var isBody: Bool { BodyFacts.keys.contains(key) }
        var label: String {
            switch key {
            case "chest": return "Chest size"
            case "being": return "What they are"
            case "carried": return "Carries"
            default: return key.prefix(1).uppercased() + key.dropFirst().replacingOccurrences(of: "_", with: " ")
            }
        }
        /// Shown under the value: nil when somebody said it.
        var mark: String? {
            switch source {
            case .guessed: return "Suggested"
            case .unconfirmed: return "Not confirmed"
            default: return nil
            }
        }
        var shown: String {
            value.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? (canEdit ? "Not set, tap to choose" : "Not set")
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
        e.wasChild == true || e.readsAsChild(clock) || (e.layers ?? []).contains { l in
            ([l.text].compactMap { $0 } + (l.sets ?? [:]).values).contains { AdultLooks.facts(look: $0).stage == .child }
        }
    }

    private static func isAdultAge(_ text: String) -> Bool { AdultLooks.facts(look: text).stage == .adult }

    /// The lines on a character's page. None for anything else.
    func lookRows(_ key: String, now: StoryMoment) -> [LookPage.Row] {
        guard let e = entry(key), e.kind == "character", !e.look.isEmpty, e.line(LookFacts.prose) == nil else { return [] }
        let animal = SheetSubject.firstSign(e.look) == .animal || SheetSubject.hasAnimalBody(e.look)
        let adult = !animal && isKnownAdult(e, now: now)
        let body = animal ? ["age", "height", "weight", "build", "skin"] : BodyFacts.keys.filter { adult || !BodyFacts.adultOnly.contains($0) }
        let others = LookFacts.keys.filter { !BodyFacts.keys.contains($0) && ($0 != "being" || e.line($0) != nil) }
        let own = e.traits.map(\.key).filter { !LookFacts.keys.contains($0) }
        let child = wasEverChild(e)
        // An adult's age is never confirmed for someone the story has had as a child, only a child's own. A hidden age
        // stays unproven whatever is confirmed.
        func confirms(_ value: String) -> Bool {
            !animal && e.ageIsOpen && e.ageHidden != true && (!child || !Self.isAdultAge(value))
        }
        return (body + others + own).map { k -> LookPage.Row in
            // A hidden age is told nowhere, so its year of birth isn't either.
            if k == "age", e.ageHidden != true, let n = DossierRules.age(born: e.born, clock: clock, chapter: now.chapter) {
                let years = "\(n) years old"
                return .init(key: k, value: years, source: e.ageIsOpen ? .unconfirmed : .stated, canEdit: false, canConfirm: confirms(years))
            }
            guard let t = e.line(k) else { return .init(key: k, source: .unknown, canEdit: true) }
            let source: LookPage.Source = t.by == .app ? .guessed : t.by == .unconfirmed ? .unconfirmed : .stated
            return .init(key: k, value: t.text, source: source, canEdit: true, canConfirm: k == "age" && confirms(t.text))
        }
    }

    /// One line the player says is so; an empty one is taken away. Returns why not, or nil when it's done.
    mutating func setLine(_ line: String, to value: String, for key: String, now: StoryMoment) -> String? {
        guard let i = entries.firstIndex(where: { $0.key == key }),
              lookRows(key, now: now).contains(where: { $0.key == line && $0.canEdit }) else { return "This can't be changed here." }
        let old = entries[i]
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if BodyFacts.keys.contains(line), !(text.isEmpty && !["age", "gender"].contains(line)) {
            guard let fit = BodyFacts.checked(line, text) else { return BodyFacts.hint(line) }
            // The chest has its own line, for known adults only.
            guard line == "chest" || BodyFacts.plain(fit) == fit else { return BodyFacts.hint(line) }
            text = fit
        }
        var e = old
        let result = e.write([LookTrait(key: line, text: text)], by: .player, also: [line], clock: clock)
        // One tap never makes an adult of a child, nor someone whose age can't be told.
        let grows = line == "age" && Self.isAdultAge(text)
        if old.readsAsChild(clock), grows || !e.readsAsChild(clock) {
            return old.ageHidden == true ? "This can't be changed here."
                : "\(old.name) is a child in this story. Growing up goes under Changes over time."
        }
        // Says no more than that: the change may be a secret, and so may the age.
        if grows, wasEverChild(old), !isKnownAdult(old) { return "This can't be changed here." }
        guard result.refused.isEmpty else { return BodyFacts.hint(line) }
        entries[i] = e
        return nil
    }

    /// The player says the age shown is right. Returns whether there was one to confirm.
    mutating func confirmAge(for key: String, now: StoryMoment) -> Bool {
        guard let i = entries.firstIndex(where: { $0.key == key }), lookRows(key, now: now).contains(where: { $0.canConfirm }) else { return false }
        entries[i].confirmAge()
        entries[i].write([], by: .app, clock: clock)        // a known adult now: what goes with that is filled in
        return true
    }
}

extension GameSession {
    /// The player corrects one line of a look. Returns why it wasn't saved, or nil when it was.
    func setLine(_ line: String, to value: String, for key: String) -> String? {
        guard let old = visualGuide.entry(key) else { return "This can't be changed here." }
        let failed = failedSheets.filter { $0.key == key && failedSheet(key, layer: $0.layer) != nil }
        if let problem = visualGuide.setLine(line, to: value, for: key, now: storyNow) { return problem }
        guard let e = visualGuide.entry(key), e != old else { return nil }
        // Nothing a picture shows was said: a sheet that failed stays failed.
        if e.pictureHash == old.pictureHash { for f in failed { noteFailedSheet(key, layer: f.layer) } }
        store.saveVisualGuide(visualGuide, for: story)
        // The chest is for their own sheet only, so the DM isn't told.
        if line != "chest", e.line(line)?.text != old.line(line)?.text {
            addHostNote("The host set \(e.name)'s \(line): \(e.line(line)?.text ?? "nothing"). It's saved: don't send it again with save_looks.")
        }
        return nil
    }

    func confirmAge(for key: String) {
        guard visualGuide.confirmAge(for: key, now: storyNow) else { return }
        store.saveVisualGuide(visualGuide, for: story)
        if let e = visualGuide.entry(key), let age = e.line("age")?.text { addHostNote("The host confirmed \(e.name)'s age: \(age).") }
    }

    /// A look described anew, from the app's own pages and helpers. `placed`: LookFacts.described. `asked` for a model's
    /// words, which the player only asked for. Returns whether anything changed.
    @discardableResult
    func describeLook(_ key: String, _ text: String, placed: [String: String] = [:], asked: Bool = false) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return false }
        let old = visualGuide.entries[i]
        guard !text.isEmpty, text != old.look else { return false }
        visualGuide.entries[i].write(LookFacts.described(text, of: old, placed: placed), by: asked ? .story : .player, asked: asked,
                                     also: visualGuide.ownKeys(of: old), clock: visualGuide.clock)
        guard visualGuide.entries[i] != old else { return false }
        store.saveVisualGuide(visualGuide, for: story)
        return true
    }
}

extension LookPage {
    /// What saving a description would do to the lines, shown before it's saved.
    struct Preview {
        struct Line: Identifiable {
            var key: String
            var label: String
            var was: String?
            var now: String?
            var id: String { key }
        }
        var lines: [Line]
        /// Words that belong to no certain line: the player says where they go.
        var left: [String]
    }
}

extension VisualGuide {
    /// Nil for anything but a character, and when the words are the ones saved.
    func lookPreview(_ key: String, _ text: String, placed: [String: String]) -> LookPage.Preview? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let old = entry(key), old.kind == "character", !text.isEmpty, text != old.look else { return nil }
        var new = old
        new.write(LookFacts.described(text, of: old, placed: placed), by: .player, also: ownKeys(of: old), clock: clock)
        let keys = LookFacts.sorted(old.traits + new.traits.filter { old.line($0.key) == nil }).map(\.key)
        let lines = keys.compactMap { k -> LookPage.Preview.Line? in
            let was = old.line(k)?.text, now = new.line(k)?.text
            guard was != now, k != "chest" else { return nil }
            return .init(key: k, label: LookPage.Row(key: k, source: .stated, canEdit: false).label, was: was, now: now)
        }
        return LookPage.Preview(lines: lines, left: LookSplit.split(text).left)
    }
}

extension VisualGuide {
    /// What this one's people differ in beyond the usual lines (horns, tail), which then has a line of its own.
    func ownKeys(of e: VisualEntry) -> Set<String> { Set((kind(of: e)?.card?.varies ?? [:]).keys.map { $0.lowercased() }) }
}
