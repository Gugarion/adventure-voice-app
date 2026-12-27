import Foundation

// The story's chapters on a joined phone. The host makes a finished chapter's page (Engine/TableChapters.swift): nearby
// it sends one when it's opened here, over iCloud this phone fetches them as they come, so they can be read while the
// host is away. This phone keeps each page and the pictures it was sent. What it shows is worked out in
// Core/KeptPictures.swift.

/// What in a state the kept pictures and pages depend on: they're gone through again only when this changed.
struct TableMarks: Equatable {
    var story: UUID?
    var chapter: Int
    var turn: Int?
    var pictures: [TablePicture]
    var chapters: [ChapterPages.Row]?
}

extension TableGuest {
    // MARK: Keeping up with the host

    /// Gives the kept pictures their places from a new state, and drops what the story stepped back past.
    func settleChapters(_ s: TableState, updated: Date?) {
        guard let story = s.storyID else { return }
        let marks = TableMarks(story: story, chapter: s.chapter, turn: s.turn, pictures: s.pictures, chapters: s.chapters)
        guard marks != settledFor else { return }
        settledFor = marks
        let kept = TablePictures.saved(story)
        let now = KeptPictures.settle(kept, chapter: s.chapter, turn: s.turn, pictures: s.pictures,
                                      covers: Set((s.chapters ?? []).compactMap(\.cover)), written: updated)
        if now.kept != kept {
            TablePictures.settle(now, story: story)
            pictureTick += 1
        }
        let pagesHere = TablePictures.chapterFiles(story).reduce(into: [Int: Date]()) { out, page in
            if let n = CloudRules.chapter(ofFile: page.key) { out[n] = page.value }
        }
        let past = KeptPictures.steppedPast(pagesHere, rows: s.chapters, written: updated)
        guard !past.isEmpty else { return }
        TablePictures.removeChapters(past, story: story)
        for n in past { pages[n] = nil }
    }

    /// The chapters the host says are finished: pages are fetched, kept and opened for these only.
    private var finishedChapters: Set<Int> { Set((state?.chapters ?? []).filter { !$0.now }.map(\.number)) }

    /// Keeps a chapter's page from the host. `file`: the name it's kept under (TablePictures.chapterFiles).
    /// `updated`: as in applyState.
    func keepChapter(_ c: TableChapter, file: String, updated: Date? = nil) {
        guard let story = state?.storyID, finishedChapters.contains(c.page.chapter) else { return }
        chapterTries.done(file)
        TablePictures.keep(c, file: file, at: updated ?? Date(), story: story)
        if readingChapter == c.page.chapter || pages[c.page.chapter] != nil { pages[c.page.chapter] = c }
        let kept = TablePictures.saved(story)
        let now = KeptPictures.settle(kept, page: c, written: updated)
        if now.kept != kept { TablePictures.settle(now, story: story) }
        pictureTick += 1
        if !usesCloud { askForPictures() }
    }

    /// Another table, or none: its pages stay on this phone, but not in memory.
    func forgetChapters() {
        pages = [:]
        readingChapter = nil
        cloudChapters = []
        settledFor = nil
        chapterTries.reset()
    }

    // MARK: Fetching

    /// A chapter was opened: its page comes from this phone if it's here, and nearby from the host too, whose page may
    /// have changed since. Its pictures open as pages of their own, so for a minute one that's here isn't asked for again.
    func openChapter(_ n: Int) {
        guard let story = state?.storyID, finishedChapters.contains(n) else { return }
        if readingChapter == n, pages[n] != nil, Date().timeIntervalSince(chapterOpened) < 60 { return }
        readingChapter = n
        chapterOpened = Date()
        if pages[n] == nil { pages[n] = TablePictures.chapter(n, story: story) }
        guard !usesCloud else { return }
        chapterTries.done(Self.nearbyFile(n))
        askForChapter(again: true)
        askForPictures()
    }

    /// Nearby: asks the host for the page of the chapter opened here, until it has come.
    func askForChapter(again: Bool = false) {
        guard !usesCloud, let n = readingChapter, again || pages[n] == nil, TableWire.hostSendsChapters(state?.version),
              !chapterTries.next(from: [Self.nearbyFile(n)], limit: 1).isEmpty else { return }
        send(.wantChapter(n))
    }

    private static func nearbyFile(_ n: Int) -> String { "\(n).json" }

    /// The pages in iCloud this phone doesn't have yet.
    var missingChapterFiles: [String] {
        guard let story = state?.storyID, !cloudChapters.isEmpty else { return [] }
        let here = TablePictures.chapterFiles(story), finished = finishedChapters
        return cloudChapters.filter { here[$0] == nil && CloudRules.chapter(ofFile: $0).map(finished.contains) == true }
    }

    /// Nearby: the pictures of the chapter opened here, and the finished chapters' covers, that this phone doesn't have.
    /// iCloud holds only the pictures in play, and the host gives earlier ones only to a phone with a seat.
    var missingChapterPictures: [TablePicture] {
        guard !usesCloud, let s = state, s.you != nil, let story = s.storyID else { return [] }
        let opened = readingChapter.flatMap { pages[$0]?.pictures } ?? []
        let covers = (s.chapters ?? []).compactMap { row in row.cover.map { TablePicture(id: $0, chapter: row.number) } }
        var skip = TablePictures.here(story).union(s.pictures.map(\.id))
        return (opened + covers).filter { skip.insert($0.id).inserted }
    }

    // MARK: Showing them

    /// The story's chapters for the contents.
    var chapterRows: [ChapterPages.Row] {
        guard state?.storyID != nil else { return [] }
        return KeptPictures.rows(state?.chapters, soFar: soFar()?.page ?? ChapterPages.Page(chapter: state?.chapter ?? 1, now: true))
    }

    /// Where a picture is kept on this phone. A page holds only ones that are here.
    func pictureFile(_ id: String) -> URL {
        TablePictures.url(id, story: state?.storyID ?? UUID())
    }

    /// The contents' covers, those that are here.
    func coverFile(_ id: String) -> URL? {
        guard let story = state?.storyID, TablePictures.has(id, story: story) else { return nil }
        return TablePictures.url(id, story: story)
    }

    /// What this phone shows for a chapter: its page as far as it's here, or why it isn't. Pictures it was sent while the
    /// chapter was played show even when the page hasn't come.
    func reading(_ n: Int) -> GuestChapter {
        guard let s = state, let story = s.storyID else { return .absent(.gone) }
        let here = TablePictures.here(story)
        func alone() -> ChapterPages.Page? { KeptPictures.alone(n, kept: TablePictures.saved(story), here: here.contains) }
        switch KeptPictures.shown(n, playing: s.chapter, rows: s.chapters, kept: pages[n] != nil, reachable: canGetChapter(n)) {
        case .gone: return .absent(.gone)
        case .coming: return alone().map { .page($0, .pageComing, speakers: [:]) } ?? .absent(.coming)
        case .away: return alone().map { .page($0, .pageOnHost, speakers: [:]) } ?? .absent(.away)
        case .soFar:
            guard let now = soFar() else { return .absent(.gone) }
            return .page(now.page, now.missing, speakers: s.speakers ?? [:])
        case .page:
            guard let c = pages[n] else { return .absent(.away) }
            let shown = KeptPictures.page(c, here: here.contains)
            // Nearby the rest is on its way, unless this phone gave up on it.
            let coming = !usesCloud && status == .connected && c.page.scenes.contains { !here.contains($0.file) && !pictureTries.gaveUp($0.file) }
            return .page(shown.page, !shown.more ? .nothing : coming ? .pictures : .picturesOnHost, speakers: c.speakers ?? [:])
        }
    }

    /// The chapter in play, by the pictures on this phone.
    private func soFar() -> (page: ChapterPages.Page, missing: GuestChapter.Missing)? {
        guard let s = state, let story = s.storyID else { return nil }
        let page = KeptPictures.soFar(chapter: s.chapter, entries: s.entries, pictures: s.pictures, kept: TablePictures.saved(story),
                                      here: TablePictures.here(story).contains)
        let missing = missingPictures.filter { $0.entry != nil }
        return (page, missing.isEmpty ? .nothing : missing.contains { !pictureTries.gaveUp($0.id) } ? .pictures : .picturesOnHost)
    }

    /// Whether a page that isn't here can still come by itself.
    private func canGetChapter(_ n: Int) -> Bool {
        if usesCloud { return cloudChapters.contains { CloudRules.chapter(ofFile: $0) == n && !chapterTries.gaveUp($0) } }
        return status == .connected && TableWire.hostSendsChapters(state?.version) && !chapterTries.gaveUp(Self.nearbyFile(n))
    }

    /// The pictures on this phone that a name is in, by chapter.
    func seenIn(_ card: String) -> [ChapterPages.SeenIn] {
        guard let s = state, let story = s.storyID else { return [] }
        return KeptPictures.seenIn(card, pictures: s.pictures, kept: TablePictures.saved(story), here: TablePictures.here(story).contains)
    }

    /// The scene pictures from before hosts said which chapter they belong to.
    var earlierPictures: [KeptPicture] {
        guard let s = state, let story = s.storyID else { return [] }
        return KeptPictures.earlier(TablePictures.saved(story), pictures: s.pictures)
    }
}

/// A chapter as a joined phone can show it now.
enum GuestChapter: Equatable {
    case page(ChapterPages.Page, Missing, speakers: [String: String])
    case absent(Absence)

    /// What the page has that this phone doesn't.
    enum Missing: Equatable {
        case nothing, pictures, picturesOnHost, pageComing, pageOnHost

        var line: String? {
            switch self {
            case .nothing: return nil
            case .pictures: return "More pictures are on their way."
            case .picturesOnHost: return "More pictures are on the host's phone."
            case .pageComing: return "The rest of this chapter is on its way."
            case .pageOnHost: return "The rest of this chapter is on the host's phone."
            }
        }
    }

    /// Why there's nothing to show.
    enum Absence: Equatable {
        case coming, away, gone

        var line: String {
            switch self {
            case .coming: return "This chapter is on its way from the host's phone."
            case .away: return "This chapter isn't on your phone yet. It comes when the host's phone can send it."
            case .gone: return "The story stepped back. This chapter is gone."
            }
        }
    }
}
