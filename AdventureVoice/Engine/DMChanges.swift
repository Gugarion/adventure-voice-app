import Foundation

/// Something the DM's tools can change while other things about it change too: a picture is painted for a look, or a
/// player edits it.
protocol DMChangeable: Codable, Equatable {
    /// The same but for its pictures, which the DM's tools don't make.
    func same(as other: Self) -> Bool
    /// This, with the pictures `now` got since the DM left it as `left`.
    func pictured(like now: Self, since left: Self) -> Self
}

extension DMChangeable {
    func same(as other: Self) -> Bool { self == other }
    func pictured(like now: Self, since left: Self) -> Self { self }
}

extension String: DMChangeable {}
extension StoryClock: DMChangeable {}
extension TableRules: DMChangeable {}
extension TableTheme: DMChangeable {}

extension WorldEntry: DMChangeable {
    func same(as other: WorldEntry) -> Bool {
        var a = self
        a.picture = other.picture
        return a == other
    }

    func pictured(like now: WorldEntry, since left: WorldEntry) -> WorldEntry {
        var out = self
        if now.picture != left.picture { out.picture = now.picture }
        return out
    }
}

extension VisualEntry: DMChangeable {
    private var unpictured: VisualEntry {
        var e = self
        e.referenceImage = nil
        e.sheet = nil
        e.photo = nil
        e.plates = nil
        e.approved = nil
        e.layers = layers?.map { layer in
            var l = layer
            l.sheet = nil
            return l
        }
        return e
    }

    func same(as other: VisualEntry) -> Bool { unpictured == other.unpictured }

    func pictured(like now: VisualEntry, since left: VisualEntry) -> VisualEntry {
        var out = self
        if now.referenceImage != left.referenceImage { out.referenceImage = now.referenceImage }
        if now.sheet != left.sheet { out.sheet = now.sheet }
        if now.photo != left.photo { out.photo = now.photo }
        if now.plates != left.plates { out.plates = now.plates }
        if now.approved != left.approved { out.approved = now.approved }
        out.layers = layers?.map { layer in
            var l = layer
            let painted = now.layers?.first { $0.id == layer.id }?.sheet
            let before = left.layers?.first { $0.id == layer.id }?.sheet
            if painted != before { l.sheet = painted }
            return l
        }
        return out
    }
}

/// One thing as it was before the DM changed it, and as the DM left it. Nil: it wasn't there.
struct DMChange<Value: DMChangeable>: Codable, Equatable {
    var before: Value?
    var left: Value?

    /// What `now` goes back to. If somebody else changed it since the DM did, it stays.
    func undone(_ now: Value?) -> Value? {
        switch (now, left) {
        case (nil, nil): return before
        case let (now?, left?) where now.same(as: left): return before?.pictured(like: now, since: left)
        default: return now
        }
    }

    /// The change with one more tool's work in it.
    static func noting(_ earlier: DMChange<Value>?, from: Value?, to: Value?) -> DMChange<Value>? {
        guard from != to else { return earlier }
        guard let earlier else { return DMChange(before: from, left: to) }
        return DMChange(before: earlier.undone(from), left: to)
    }
}

/// What the DM's tools changed in the story during a turn, piece by piece, so a turn that's put back takes only that
/// with it.
struct DMChanges: Codable, Equatable {
    var looks: [String: DMChange<VisualEntry>] = [:]
    var style: DMChange<String>?
    var clock: DMChange<StoryClock>?
    var world: [String: DMChange<WorldEntry>] = [:]
    var rules: DMChange<TableRules>?
    var theme: DMChange<TableTheme>?
    var pronunciations: DMChange<Pronunciations>?
    /// Fingerprints only: the text is in the turn's restore point.
    var bible: DMChange<String>?

    struct Pronunciations: DMChangeable {
        var all: [Pronunciation]
    }

    mutating func note(from a: GameSession.TurnSnapshot, to b: GameSession.TurnSnapshot) {
        if a.guide != b.guide {
            Self.note(&looks, from: a.guide.entries, to: b.guide.entries, key: { $0.key })
            style = DMChange.noting(style, from: a.guide.style, to: b.guide.style)
            clock = DMChange.noting(clock, from: a.guide.clock, to: b.guide.clock)
        }
        if a.world != b.world { Self.note(&world, from: a.world.entries, to: b.world.entries, key: { $0.id }) }
        rules = DMChange.noting(rules, from: a.tableRules, to: b.tableRules)
        theme = DMChange.noting(theme, from: a.tableTheme, to: b.tableTheme)
        pronunciations = DMChange.noting(pronunciations, from: Pronunciations(all: a.pronunciations),
                                         to: Pronunciations(all: b.pronunciations))
        if a.bible != b.bible {
            bible = DMChange.noting(bible, from: RewindRules.digest(a.bible), to: RewindRules.digest(b.bible))
        }
    }

    func undo(in s: inout GameSession.TurnSnapshot) {
        Self.undo(looks, in: &s.guide.entries, key: { $0.key })
        if let style { s.guide.style = style.undone(s.guide.style) ?? s.guide.style }
        if let clock { s.guide.clock = clock.undone(s.guide.clock) }
        Self.undo(world, in: &s.world.entries, key: { $0.id })
        if let rules { s.tableRules = rules.undone(s.tableRules) }
        if let theme { s.tableTheme = theme.undone(s.tableTheme) }
        if let pronunciations {
            s.pronunciations = pronunciations.undone(Pronunciations(all: s.pronunciations))?.all ?? s.pronunciations
        }
    }

    /// The story's bible goes back to `saved` only if the DM alone changed it since then.
    func goesBack(to saved: String, from now: String) -> Bool {
        guard let bible else { return false }
        return bible.undone(RewindRules.digest(now)) == RewindRules.digest(saved)
    }

    private static func note<T: DMChangeable>(_ changes: inout [String: DMChange<T>], from a: [T], to b: [T],
                                              key: (T) -> String) {
        let old = Dictionary(a.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        let new = Dictionary(b.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        for id in Set(old.keys).union(new.keys) {
            changes[id] = DMChange.noting(changes[id], from: old[id], to: new[id])
        }
    }

    private static func undo<T: DMChangeable>(_ changes: [String: DMChange<T>], in all: inout [T], key: (T) -> String) {
        for (id, change) in changes.sorted(by: { $0.key < $1.key }) {
            let at = all.firstIndex { key($0) == id }
            let back = change.undone(at.map { all[$0] })
            if let at {
                if let back { all[at] = back } else { all.remove(at: at) }
            } else if let back {
                all.append(back)
            }
        }
    }
}
