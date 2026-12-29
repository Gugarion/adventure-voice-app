import Foundation

/// The host's "approved" on a picture of a world: this picture, for this look. A changed look or another picture ends
/// it by itself. It travels with a shared universe, where it's the maker's word.
struct PictureMark: Codable, Hashable {
    var file: String                     // in the art folder, a plain name
    var lookHash: String                 // PlateRules.lookHash of the look it was approved for
    var date: Date
    /// What painted it, when that's known (PlateRules.pcEngine or phoneEngine).
    var engine: String? = nil
    /// Approved on this player's own phone; nil for a mark that came with someone's file.
    var yours: Bool? = nil
}

enum PictureMarks {
    struct Picture: Hashable {
        var file: String
        var plate: Plate? = nil          // nil for the reference picture
    }

    enum State: Hashable { case approved, lookChanged, waiting, missing }

    /// One picture a world has or still needs.
    struct Item: Identifiable, Hashable {
        var key: String
        var name: String
        var group: UniverseManifest.PictureGroup
        var file: String? = nil
        var label: String? = nil
        var state: State
        /// False for a picture painted from an earlier look, too.
        var canApprove = false
        var lookHash = ""
        var id: String { key + "/" + (file ?? "") }
    }

    /// The pictures an entry has now, its reference first. A plate from an earlier look counts only while it's marked.
    static func pictures(of e: VisualEntry) -> [Picture] {
        var out = e.referenceImage.map { [Picture(file: $0)] } ?? []
        let hash = PlateRules.lookHash(e.look)
        for p in e.plates ?? [] where p.draft != true && !out.contains(where: { $0.file == p.file }) {
            if p.lookHash == hash || mark(on: p.file, of: e) != nil { out.append(Picture(file: p.file, plate: p)) }
        }
        return out
    }

    static func mark(on file: String?, of e: VisualEntry) -> PictureMark? {
        guard let file else { return nil }
        return e.approved?.first { $0.file == file }
    }

    /// Still a picture of this entry, approved for the look it has now.
    static func holds(_ m: PictureMark, of e: VisualEntry) -> Bool {
        m.lookHash == PlateRules.lookHash(e.look) && pictures(of: e).contains { $0.file == m.file && isCurrent($0, of: e) }
    }

    private static func isCurrent(_ p: Picture, of e: VisualEntry) -> Bool {
        p.plate.map { $0.lookHash == PlateRules.lookHash(e.look) } ?? true
    }

    /// Nothing paints over this picture unasked. That stays so when the look has changed since: the new painting is
    /// shown beside it, and the host chooses.
    static func guards(_ file: String?, of e: VisualEntry) -> Bool { mark(on: file, of: e) != nil }

    /// A new sheet, or a new turnaround (`plate`), would take the place of an approved picture.
    static func replacesApproved(_ e: VisualEntry, plate: Plate.Role? = nil) -> Bool {
        guards(e.referenceImage, of: e) || guards(plate.flatMap { PlateRules.plate($0, of: e) }?.file, of: e)
    }

    /// A creature needs its turnaround painted unasked: it has no sheet a scene can use, or its look changed.
    static func wantsTurnaround(_ e: VisualEntry, stale: Bool) -> Bool {
        stale || (PlateRules.sceneReference(e.referenceImage, of: e) == nil && !replacesApproved(e, plate: .turnaround))
    }

    // MARK: Changing them

    /// The look only gained what the app filled in, or lost it: pictures and marks for the words before (`look`) are
    /// for the words now.
    static func follow(from look: String, in e: inout VisualEntry) {
        let was = PlateRules.lookHash(look), now = PlateRules.lookHash(e.look)
        guard was != now else { return }
        e.plates = e.plates?.map { p in
            var p = p
            if p.lookHash == was { p.lookHash = now }
            return p
        }
        e.approved = e.approved?.map { m in
            var m = m
            if m.lookHash == was { m.lookHash = now }
            return m
        }
    }

    /// `e` with the look `other` has, when the two say the same but for what the app filled in; nil when they don't.
    private static func matched(_ e: VisualEntry, to other: VisualEntry) -> VisualEntry? {
        guard e.look != other.look else { return e }
        var a = e, b = other
        a.dropGuessed()
        b.dropGuessed()
        guard DossierRules.sameWords(a.look, b.look) else { return nil }
        var out = e
        out.look = other.look
        follow(from: e.look, in: &out)
        return out
    }


    /// Approves a picture for the look with that hash, or takes the approval back.
    static func set(_ on: Bool, _ file: String, of e: inout VisualEntry, lookHash: String, now: Date = Date()) {
        var marks = (e.approved ?? []).filter { $0.file != file }
        if on {
            let engine = e.plates?.first { $0.file == file }?.engine
            marks.append(PictureMark(file: file, lookHash: lookHash, date: now, engine: engine, yours: true))
        }
        e.approved = marks
        prune(&e)
    }

    /// Marks on pictures that aren't there any more go.
    static func prune(_ e: inout VisualEntry) {
        let files = Set(pictures(of: e).map(\.file))
        let kept = (e.approved ?? []).filter { files.contains($0.file) }
        e.approved = kept.isEmpty ? nil : kept
    }

    /// The marks of `from` as they go with `e`, the same entry on its way into a file: only those that hold, for the
    /// look as it goes (a very long one is cut), and nobody's own.
    static func shared(_ from: VisualEntry, as e: VisualEntry) -> [PictureMark]? {
        let hash = PlateRules.lookHash(e.look), files = Set(pictures(of: e).map(\.file))
        let kept = (from.approved ?? []).filter { holds($0, of: from) && files.contains($0.file) }.map { m in
            var m = m
            m.lookHash = hash
            m.yours = nil
            return m
        }
        return kept.isEmpty ? nil : kept
    }

    /// The player's own marks on `mine` that count for `theirs` too: its look is the same.
    static func own(_ mine: VisualEntry, for theirs: VisualEntry) -> [PictureMark] {
        guard mine.key == theirs.key, let mine = matched(mine, to: theirs) else { return [] }
        return (mine.approved ?? []).filter { $0.yours == true && holds($0, of: mine) }
    }

    /// An update's version of an entry with the pictures the player approved kept in it, as long as its look is the
    /// same. Where the player approved the update's own picture later, that one stays.
    static func keepOwn(of mine: VisualEntry, in theirs: VisualEntry) -> VisualEntry {
        let marks = own(mine, for: theirs)
        guard !marks.isEmpty, let mine = matched(mine, to: theirs) else { return theirs }
        var e = theirs
        for m in marks {
            func later(_ file: String?) -> Bool {
                guard let file, file != m.file, let t = mark(on: file, of: theirs) else { return false }
                return t.yours == true && holds(t, of: theirs) && t.date > m.date
            }
            var kept = false
            if mine.referenceImage == m.file, !later(theirs.referenceImage) {
                e.referenceImage = m.file
                e.sheet = mine.sheet
                kept = true
            }
            if let p = mine.plates?.first(where: { $0.file == m.file && $0.draft != true }),
               !(theirs.plates ?? []).contains(where: { sameSlot($0, p) && later($0.file) }) {
                e.plates = (e.plates ?? []).filter { !sameSlot($0, p) } + [p]
                kept = true
            }
            guard kept else { continue }
            e.approved = (e.approved ?? []).filter { $0.file != m.file } + [m]
        }
        prune(&e)
        return e
    }

    private static func sameSlot(_ a: Plate, _ b: Plate) -> Bool {
        a.role == b.role && a.draft != true
            && (a.role != .view || PlateRules.viewID(a.label ?? "") == PlateRules.viewID(b.label ?? ""))
    }

    /// Which marks in a new starting point are the player's own. The story says so, except about a picture the old
    /// starting point had with the same look: there the universe's page is where it was approved, or taken back.
    /// `differs` says whether the old one had another picture under that name.
    static func ownMarks(in e: VisualEntry, story: VisualEntry?, old: VisualEntry?,
                         differs: (String) -> Bool = { _ in false }) -> VisualEntry {
        var e = e
        let was = old.flatMap { matched($0, to: e) }
        for p in pictures(of: e) where isCurrent(p, of: e) {
            guard was.flatMap({ mark(on: p.file, of: $0) }) != nil || story.flatMap({ mark(on: p.file, of: $0) }) != nil else { continue }
            let known = (was.map { o in pictures(of: o).contains { $0.file == p.file } } ?? false) && !differs(p.file)
            guard let from = known ? was : story else { continue }
            if let m = own(from, for: e).first(where: { $0.file == p.file }) {
                e.approved = (e.approved ?? []).filter { $0.file != p.file } + [m]
            } else if known, let story, mark(on: p.file, of: story)?.yours == true {
                e.approved?.removeAll { $0.file == p.file }
            }
        }
        prune(&e)
        return e
    }

    // MARK: The page

    /// Every picture the shown entries have or need, by group. `shown` are the entries as they may be seen, `looks` the
    /// same entries whole.
    static func items(shown: [VisualEntry], looks: VisualGuide, has: (String) -> Bool) -> [Item] {
        let whole = Dictionary(looks.entries.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let all = shown.flatMap { s -> [Item] in
            let e = whole[s.key] ?? s
            var blank = Item(key: e.key, name: e.name, group: UniverseLibrary.group(of: e), state: .missing)
            blank.lookHash = PlateRules.lookHash(e.look)
            let there = pictures(of: e).filter { has($0.file) }
            if there.isEmpty { return needsOne(e) ? [blank] : [] }
            return there.map { p in
                var i = blank
                i.file = p.file
                i.label = p.plate.map(label)
                i.state = mark(on: p.file, of: e).map { holds($0, of: e) ? .approved : .lookChanged } ?? .waiting
                i.canApprove = isCurrent(p, of: e)
                return i
            }
        }
        return UniverseManifest.PictureGroup.allCases.flatMap { g in all.filter { $0.group == g } }
    }

    /// Emblems, patterns, clothes and things stay words unless someone gave them a picture.
    private static func needsOne(_ e: VisualEntry) -> Bool {
        switch UniverseLibrary.group(of: e) {
        case .characters, .kinds, .places: return true
        case .designs: return SharedDesignRules.Form(e.form) == .building
        default: return false
        }
    }

    static func label(_ p: Plate) -> String {
        let s = p.role == .view ? p.label ?? PlateRules.label(.view) : PlateRules.label(p.role)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// "Pictures: 9 of 14 approved"
    static func line(_ items: [Item]) -> String {
        "Pictures: \(items.filter { $0.state == .approved }.count) of \(items.count) approved"
    }

    static func says(_ state: State) -> String {
        switch state {
        case .approved: return "Approved"
        case .lookChanged: return "The look changed since you approved it"
        case .waiting: return "Not approved yet"
        case .missing: return "No picture yet"
        }
    }
}
