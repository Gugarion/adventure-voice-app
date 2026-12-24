import Foundation

/// A scene painted again. A turn has one picture in use; a new painting of it (Paint again, From my PC, Image
/// Playground) waits beside it as a draft until the host keeps one, and the other is deleted at once, like a
/// reference sheet's draft (SheetFixRules). A redraw after a look or style change replaces the picture outright,
/// since the old one shows the old look. Stories from before kept every attempt; `tidy` drops all but the
/// picture in use and the newest draft.
enum RepaintRules {
    struct Turn: Codable, Hashable { let chapter: Int; let turn: Int }

    /// The picture in use for a turn: the chosen one, else the newest that isn't a draft.
    static func current(_ pics: [Illustration]) -> Illustration? {
        pics.last { $0.chosen && $0.draft != true } ?? pics.last { $0.draft != true }
    }

    /// The new painting waiting to be compared, if any.
    static func draft(_ pics: [Illustration]) -> Illustration? {
        guard current(pics) != nil else { return nil }       // alone, a draft is simply the picture
        return pics.last { $0.draft == true }
    }

    /// What a story keeps: for each turn the picture in use (marked chosen) and the newest draft. A draft with
    /// nothing beside it becomes the picture in use. Order is kept.
    static func tidy(_ all: [Illustration]) -> (keep: [Illustration], drop: [Illustration]) {
        var keep: [UUID: Illustration] = [:]
        for (_, pics) in Dictionary(grouping: all, by: { Turn(chapter: $0.chapter, turn: $0.turn) }) {
            if let c = current(pics) {
                var c = c
                c.chosen = true
                keep[c.id] = c
                if var d = draft(pics) {
                    d.chosen = false
                    keep[d.id] = d
                }
            } else if var d = pics.last {
                d.draft = nil
                d.chosen = true
                keep[d.id] = d
            }
        }
        return (all.compactMap { keep[$0.id] }, all.filter { keep[$0.id] == nil })
    }

    /// Whether `tidy` would change anything (so a story that's already tidy isn't saved again).
    static func needsTidy(_ all: [Illustration]) -> Bool {
        tidy(all).keep != all
    }

    /// A new picture for a turn arrives. With a picture already in use it's a draft beside it (an earlier draft
    /// goes), unless it's a redraw, which replaces the picture (and any draft). Returns the list and the dropped.
    static func arrive(_ new: Illustration, redraw: Bool, in all: [Illustration]) -> (list: [Illustration], drop: [Illustration]) {
        let here = { (p: Illustration) in p.chapter == new.chapter && p.turn == new.turn }
        let pics = all.filter(here)
        var new = new
        var drop: [Illustration]
        if redraw || current(pics) == nil {
            new.chosen = true
            new.draft = nil
            drop = pics
        } else {
            new.chosen = false
            new.draft = true
            drop = pics.filter { $0.draft == true }
        }
        let gone = Set(drop.map(\.id))
        return (all.filter { !gone.contains($0.id) } + [new], drop)
    }

    /// The host keeps one of the two: the new painting (the old one goes) or the old one (the draft goes).
    static func keep(new: Bool, chapter: Int, turn: Int, in all: [Illustration]) -> (list: [Illustration], drop: [Illustration]) {
        let pics = all.filter { $0.chapter == chapter && $0.turn == turn }
        guard let current = current(pics), let draft = draft(pics) else { return (all, []) }
        let drop = new ? [current] : [draft]
        let gone = Set(drop.map(\.id))
        var list = all.filter { !gone.contains($0.id) }
        if new, let i = list.firstIndex(where: { $0.id == draft.id }) {
            list[i].draft = nil
            list[i].chosen = true
        }
        return (list, drop)
    }

    /// The files of dropped pictures that can be deleted: not used by a picture that stays, a look's reference
    /// picture (a scene can be made a reference) or anything else in `inUse`.
    static func deletable(_ drop: [Illustration], keeping list: [Illustration], inUse: Set<String>) -> [String] {
        let used = inUse.union(list.map(\.file))
        var out: [String] = []
        for f in drop.map(\.file) where !used.contains(f) && !out.contains(f) { out.append(f) }
        return out
    }

    /// Stepping back to an earlier point: its pictures whose files still exist. A turn whose saved picture was
    /// deleted since (another one was kept) keeps the picture it has now, so stepping back never leaves a hole.
    static func restore(saved: [Illustration], current now: [Illustration], exists: (String) -> Bool) -> [Illustration] {
        var out = saved.filter { exists($0.file) }
        let had = Set(saved.map { Turn(chapter: $0.chapter, turn: $0.turn) })
        let have = Set(out.map { Turn(chapter: $0.chapter, turn: $0.turn) })
        for t in had.subtracting(have) {
            if let p = current(now.filter { $0.chapter == t.chapter && $0.turn == t.turn }), exists(p.file) { out.append(p) }
        }
        return tidy(out).keep
    }
}
