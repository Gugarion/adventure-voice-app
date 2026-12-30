import Foundation

// The host's buttons on a people's card: a detail in both lists is settled one way or the other, and what left one
// of the lists can be put back.

/// A detail that is shared and varies at once, with the people as either answer would make it.
struct KindCardConflict: Identifiable, Equatable {
    /// The key in `varies`.
    var trait: String
    var aspect: KindSplit.Aspect
    /// What every member has, as written: "silver hair".
    var shared: String
    var range: String
    /// The people when every member has it, and when members differ in it. Nil: that can't be done by itself.
    var same: VisualEntry?
    var differ: VisualEntry?

    var id: String { trait + "/" + aspect.rawValue }
    /// "Skin colour". A trait that already names what it is about ("horn shape", "build") stays as it is.
    var title: String {
        let name = KindSplit.namesAspect(trait) ? trait : trait + " " + aspect.rawValue
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

extension VisualEntry {
    /// Everything in both lists, also on a card the host saved.
    var cardConflicts: [KindCardConflict] {
        guard kind == KindRules.kind, let card else { return [] }
        let all = KindSplit.overlaps(look: line(LookFacts.prose)?.text ?? "", card: card)
        var out: [KindCardConflict] = []
        for o in all where !out.contains(where: { $0.trait == o.trait && $0.aspect == o.aspect }) {
            var said: [String] = []
            for x in all where x.trait == o.trait && x.aspect == o.aspect && !said.contains(where: { $0.lowercased() == x.was.lowercased() }) {
                said.append(x.was)
            }
            out.append(KindCardConflict(trait: o.trait, aspect: o.aspect, shared: said.joined(separator: ", "), range: card.varies[o.trait] ?? "",
                                        same: settled(o, differs: false), differ: settled(o, differs: true)))
        }
        return out
    }

    /// What left one of the lists and can still go back, newest first: nobody has changed that detail since.
    var cardMoves: [KindCard.Moved] {
        guard kind == KindRules.kind, let card else { return [] }
        var out: [KindCard.Moved] = []
        for m in (card.moved ?? []).reversed() {
            let fits = m.from == .varies ? card.varies[m.trait] == m.left
                : KindSplit.holds(m, look: line(LookFacts.prose)?.text ?? "", card: card)
            // The same words taken out of two places are one row.
            let isTwice = out.contains {
                $0.trait == m.trait && $0.aspect == m.aspect && ($0.from == .varies) == (m.from == .varies)
                    && $0.was.lowercased() == m.was.lowercased()
            }
            if fits, !isTwice { out.append(m) }
        }
        return out
    }

    /// This people with one detail settled everywhere it stands, or nil when that can't be done.
    private func settled(_ o: KindSplit.Overlap, differs: Bool) -> VisualEntry? {
        var e = self
        func next() -> KindSplit.Overlap? {
            KindSplit.overlaps(look: e.line(LookFacts.prose)?.text ?? "", card: e.card ?? KindCard())
                .first { $0.trait == o.trait && $0.aspect == o.aspect }
        }
        // Each round takes words out of one of the lists, so this ends.
        while let hit = next() {
            var s = KindSplit.Settle(trait: o.trait, differs: differs, words: hit.words.map { $0.lowercased() })
            if !differs {
                guard let left = KindSplit.range(e.card?.varies[o.trait] ?? "", without: o.aspect) else { return nil }
                s.range = left
            }
            guard case .success = e.settle(s, hostAsked: true) else { return nil }
        }
        return e
    }
}

extension GameSession {
    /// The host says of a detail in both lists that every member has it, or that they differ in it. Nothing happens
    /// when the card has changed since the button was drawn.
    func settleKindCard(_ key: String, _ conflict: KindCardConflict, differs: Bool) {
        guard let now = visualGuide.entry(key)?.cardConflicts.first(where: { $0.id == conflict.id }), now == conflict,
              let new = differs ? now.differ : now.same else { return }
        saveKindCard(new, note: differs ? KindRules.movedNote(new.name, [now.trait])
                     : "Every \(new.name) has \(now.shared): that no longer varies.")
    }

    /// The host puts back what left one of the lists. The app leaves the card alone from then on.
    func putBackKindWords(_ key: String, _ m: KindCard.Moved) {
        guard var e = visualGuide.entry(key), e.cardMoves.contains(m) else { return }
        e.putBack(m)
        saveKindCard(e, note: m.from == .varies ? "Members of \(e.name) differ in \(m.trait) again: \(m.full)."
                     : "Every \(e.name) has \(m.was) again.")
    }

    /// No picture is painted by itself: the host is asked when the shared words have changed.
    private func saveKindCard(_ new: VisualEntry, note: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == new.key }) else { return }
        let before = visualGuide
        visualGuide.entries[i] = new
        store.saveVisualGuide(visualGuide, for: story)
        addHostNote("The host settled a detail on the card of \(new.name). \(note) It's saved and locked.")
        offerRepaints(since: before)
    }
}
