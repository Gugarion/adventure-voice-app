import Foundation

/// Which picture stands for a story, a chapter, a universe or a universe file on Home. Nothing here is stored: a cover
/// is chosen from the pictures there are, so it can't outlive them. `maySee` leaves out pictures of moments the
/// person holding the phone may not see.
enum CoverRules {
    /// The picture in use for every turn that has one, in the order the story was told. A draft waiting beside a
    /// picture never counts.
    static func inUse(_ all: [Illustration], maySee: (Illustration) -> Bool = { _ in true }) -> [Illustration] {
        Dictionary(grouping: all) { RepaintRules.Turn(chapter: $0.chapter, turn: $0.turn) }.values
            .compactMap { RepaintRules.current($0) }
            .filter(maySee)
            .sorted { ($0.chapter, $0.turn) < ($1.chapter, $1.turn) }
    }

    /// A story's cover: where it is now. Repainting an old turn doesn't change it.
    static func story(_ all: [Illustration], maySee: (Illustration) -> Bool = { _ in true }) -> Illustration? {
        inUse(all, maySee: maySee).last
    }

    /// A finished chapter's cover: its last wide picture with people in it, else its last with people, else its last.
    static func chapter(_ number: Int, of all: [Illustration], maySee: (Illustration) -> Bool = { _ in true }) -> Illustration? {
        let pics = inUse(all, maySee: maySee).filter { $0.chapter == number }
        return pics.last { !$0.focus.isEmpty && SceneShotRules.shot($0.shot) == .wide }
            ?? pics.last { !$0.focus.isEmpty }
            ?? pics.last
    }

    /// The chapters whose pictures may be shown. The one being played has no cover until it's finished, and one that
    /// hasn't begun isn't there at all.
    static func finished(chapter: Int, complete: Bool) -> [Int] {
        let last = complete ? chapter : chapter - 1
        return last < 1 ? [] : Array(1...last)
    }

    /// The first picture of a place among these looks, for a universe. Reference sheets (several views side by side),
    /// drafts and anything made from a photo don't make a cover, and neither does a picture that isn't there (`has`).
    static func place(_ looks: [VisualEntry], openly: (VisualEntry) -> Bool = { _ in true }, has: (String) -> Bool = { _ in true }) -> String? {
        for look in looks where look.kind == "place" && look.photo == nil && openly(look) {
            if let view = look.plates?.first(where: { $0.role == .view && $0.draft != true && has($0.file) }) { return view.file }
            if let picture = look.referenceImage, look.sheet != true, has(picture) { return picture }
        }
        return nil
    }

    /// Whether the whole table knows this place (`seen`: the entries it knows). A look the world has no entry for
    /// isn't known to be open, so it doesn't count.
    static func isOpen(_ look: VisualEntry, in world: World, seen: Set<String>) -> Bool {
        NamePages.entry(for: look, in: world).map { seen.contains($0.id) } ?? false
    }
}
