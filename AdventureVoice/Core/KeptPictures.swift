import Foundation

/// A picture a joined phone keeps from a table, as a line in that phone's own list.
struct KeptPicture: Codable, Hashable, Identifiable {
    var id: String
    var key: String?
    var name: String?
    var caption: String?
    var saved = Date()
    /// A scene picture's place in the story, and the world cards of who and where it shows (TablePicture). Nil for one
    /// that came before hosts said so, and for a reference picture (`key`).
    var chapter: Int? = nil
    var turn: Int? = nil
    var shows: [String]? = nil

    var isScene: Bool { key == nil }

    fileprivate func placed(like p: TablePicture) -> KeptPicture {
        var k = self
        (k.chapter, k.turn, k.shows) = (p.chapter, p.turn, p.shows)
        return k
    }
}

extension TableChapter {
    /// Its pictures, as the table lists them.
    var pictures: [TablePicture] {
        page.scenes.map { TablePicture(id: $0.file, chapter: $0.turn.chapter, turn: $0.turn.turn, shows: shows?[$0.file]) }
    }
}

/// What a joined phone shows of a story's chapters from what it has: the host's state, the pages it asked for and the
/// pictures it keeps. The host's story leads: what it stepped back past goes here too.
enum KeptPictures {
    // MARK: Keeping up with the host

    struct Settled: Equatable {
        var kept: [KeptPicture] = []
        var gone: [String] = []
    }

    /// The kept pictures after a state from the host: each gets its place in the story, and the ones the story no
    /// longer has go. The host lists every picture in use from the first one it names on, so one missing from there was
    /// repainted or its turn was taken back. `turn` is the host's latest (TableState.turn), and `covers` the finished
    /// chapters' (one fetched for the contents has no turn until its page comes). `written`: when the host wrote the
    /// state, over iCloud, where it may be from before a picture that came from the same host nearby.
    static func settle(_ kept: [KeptPicture], chapter: Int, turn: Int?, pictures: [TablePicture], covers: Set<String>,
                       written: Date? = nil) -> Settled {
        let named = byID(pictures)
        let first = pictures.filter { $0.chapter == chapter }.compactMap(\.turn).min() ?? .max
        return settle(kept) { k in
            // One listed without a place (the picture a look was taken from, or by an older host) keeps the one it had.
            if let p = named[k.id] { return p.chapter == nil ? k : k.placed(like: p) }
            guard k.isScene, let turn, let c = k.chapter else { return k }
            if let written, k.saved > written { return k }
            guard let t = k.turn else { return covers.contains(k.id) ? k : nil }
            return c > chapter || (c == chapter && (t > turn || t >= first)) ? nil : k
        }
    }

    /// The kept pictures after a finished chapter's page: the chapter's pictures are the ones on its page. `written`:
    /// as above, for a page from iCloud.
    static func settle(_ kept: [KeptPicture], page: TableChapter, written: Date? = nil) -> Settled {
        let named = byID(page.pictures)
        return settle(kept) { k in
            if let p = named[k.id] { return k.placed(like: p) }
            if let written, k.saved > written { return k }
            return k.isScene && k.chapter == page.page.chapter ? nil : k
        }
    }

    /// The kept pages of chapters that aren't finished any more. An older host doesn't say, so they stay, and so does
    /// one that is newer than what iCloud says (`written`). `pages`: when each was so at the host's.
    static func steppedPast(_ pages: [Int: Date], rows: [ChapterPages.Row]?, written: Date? = nil) -> [Int] {
        guard let rows else { return [] }
        let finished = Set(rows.filter { !$0.now }.map(\.number))
        return pages.filter { !finished.contains($0.key) && $0.value <= written ?? .distantFuture }.keys.sorted()
    }

    private static func settle(_ kept: [KeptPicture], _ place: (KeptPicture) -> KeptPicture?) -> Settled {
        kept.reduce(into: Settled()) { out, k in
            if let now = place(k) { out.kept.append(now) } else { out.gone.append(k.id) }
        }
    }

    private static func byID(_ pictures: [TablePicture]) -> [String: TablePicture] {
        Dictionary(pictures.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: Its pages

    /// What a phone shows for a chapter.
    enum Shown: Equatable {
        case soFar      // the chapter in play: its pictures, from what's on this phone
        case page       // the page it keeps
        case coming     // the page is on its way from the host's phone
        case away       // the page isn't here and the host can't be asked now
        case gone       // the story stepped back before it
    }

    static func shown(_ number: Int, playing: Int, rows: [ChapterPages.Row]?, kept: Bool, reachable: Bool) -> Shown {
        guard let rows else { return number == playing ? .soFar : .gone }
        guard let row = rows.first(where: { $0.number == number }) else { return .gone }
        if row.now { return .soFar }
        return kept ? .page : reachable ? .coming : .away
    }

    /// The chapters in the contents. An older host names none, so there's only the one in play, by its pictures here.
    static func rows(_ told: [ChapterPages.Row]?, soFar: @autoclosure () -> ChapterPages.Page) -> [ChapterPages.Row] {
        if let told { return told }
        let page = soFar()
        return [ChapterPages.Row(number: page.chapter, now: true, pictures: page.scenes.count)]
    }

    /// The chapter in play, by the pictures on this phone (`here`). An older host doesn't number its turns, so the
    /// story's own rows stand in: they run in the same order.
    static func soFar(chapter: Int, entries: [TableEntry], pictures: [TablePicture], kept: [KeptPicture], here: (String) -> Bool) -> ChapterPages.Page {
        var files: [Int: (id: String, entry: Int?)] = [:]
        for k in kept where k.isScene && k.chapter == chapter { if let t = k.turn { files[t] = (k.id, nil) } }
        for p in pictures { if let e = p.entry { files[p.turn ?? e] = (p.id, e) } }
        let said = Dictionary(entries.filter(\.dm).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let captions = Dictionary(kept.map { ($0.id, $0.caption) }, uniquingKeysWith: { a, _ in a })
        let scenes = files.filter { here($0.value.id) }.sorted { $0.key < $1.key }.map { turn, file in
            ChapterPages.Scene(turn: .init(chapter: chapter, turn: turn), file: file.id,
                               words: file.entry.flatMap { said[$0] }.flatMap(words) ?? words(captions[file.id] ?? nil))
        }
        return ChapterPages.Page(chapter: chapter, now: true, scenes: scenes)
    }

    /// A finished chapter whose page isn't here, by the pictures of it that are. Nil when there are none.
    static func alone(_ chapter: Int, kept: [KeptPicture], here: (String) -> Bool) -> ChapterPages.Page? {
        let scenes = kept.filter { $0.isScene && $0.chapter == chapter && here($0.id) }
            .compactMap { k in k.turn.map { ChapterPages.Scene(turn: .init(chapter: chapter, turn: $0), file: k.id, words: words(k.caption)) } }
            .sorted { $0.turn.turn < $1.turn.turn }
        return scenes.isEmpty ? nil : ChapterPages.Page(chapter: chapter, now: false, scenes: scenes)
    }

    /// The start of a turn's words is kept with its picture (`captionLength`): its first sentence stands in for them.
    private static func words(_ caption: String?) -> ChapterPages.Words? {
        guard let caption else { return nil }
        let first = SceneStageRules.caption(caption)
        guard !first.isEmpty else { return nil }
        return ChapterPages.Words(body: caption.count >= captionLength && caption.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(first) ? first + "…" : first)
    }

    static let captionLength = 160

    private static func words(_ e: TableEntry) -> ChapterPages.Words? {
        SceneStageRules.hasWords(e.text) ? ChapterPages.Words(body: e.text, speech: e.speech ?? []) : nil
    }

    /// A finished chapter's page with only the pictures on this phone, and whether it has more.
    static func page(_ c: TableChapter, here: (String) -> Bool) -> (page: ChapterPages.Page, more: Bool) {
        var page = c.page
        page.scenes = page.scenes.filter { here($0.file) }
        if let cover = page.cover, !here(cover) { page.cover = nil }
        return (page, page.scenes.count < c.page.scenes.count)
    }

    /// The pictures on this phone that a name is in, by chapter. `card` is its world card here.
    static func seenIn(_ card: String, pictures: [TablePicture], kept: [KeptPicture], here: (String) -> Bool) -> [ChapterPages.SeenIn] {
        var found: [ChapterPages.Turn: String] = [:]
        func add(_ id: String, _ chapter: Int?, _ turn: Int?, _ shows: [String]?) {
            guard let chapter, let turn, shows?.contains(card) == true, here(id) else { return }
            found[ChapterPages.Turn(chapter: chapter, turn: turn)] = id
        }
        for k in kept where k.isScene { add(k.id, k.chapter, k.turn, k.shows) }
        for p in pictures { add(p.id, p.chapter, p.turn, p.shows) }
        return Dictionary(grouping: found, by: \.key.chapter).sorted { $0.key < $1.key }.map { chapter, scenes in
            ChapterPages.SeenIn(chapter: chapter, scenes: scenes.sorted { $0.key.turn < $1.key.turn }
                .map { ChapterPages.Scene(turn: $0.key, file: $0.value) })
        }
    }

    /// The scene pictures nobody has said the chapter of, oldest first: they came from an older host.
    static func earlier(_ kept: [KeptPicture], pictures: [TablePicture]) -> [KeptPicture] {
        let named = byID(pictures)
        return kept.filter { $0.isScene && $0.chapter == nil && named[$0.id] == nil }.sorted { $0.saved < $1.saved }
    }
}
