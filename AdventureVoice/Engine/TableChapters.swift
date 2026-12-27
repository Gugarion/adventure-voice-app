import Foundation

/// The story's pictures and finished chapters as other phones get them (Core/TableWire.swift): pictures by id, never by
/// file, and nothing a page doesn't show everyone at the table.
extension GameSession {
    /// The id a picture goes by at the table: its file's name without the ending.
    nonisolated static func pictureID(_ file: String) -> String { file.lastIndex(of: ".").map { String(file[..<$0]) } ?? file }

    /// Which turns the whole table may see again on a chapter's page. The host's own unlocks never count here.
    var tableMaySee: ChapterPages.MaySee { ChapterPages.everything }

    /// The pictures other phones should have: each shown scene's chosen picture, the reference pictures
    /// of the looks that phone may know of and the pictures of the world entries that phone may see (`cards`).
    func tablePictures(for entries: [Entry], cards: [WorldCard]) -> [TablePicture] {
        let shown = looks(for: cards), ids = cardIDs(of: shown, among: cards)
        var out: [TablePicture] = []
        for e in entries where e.role == .dm {
            guard let turn = e.dmTurn else { continue }
            if let p = RepaintRules.current(pictures(chapter: story.chapter, turn: turn)) {
                out.append(TablePicture(id: Self.pictureID(p.file), entry: e.id, chapter: p.chapter, turn: p.turn, shows: Self.cards(in: p, ids)))
            }
        }
        for v in shown {
            if let file = v.referenceImage {
                out.append(TablePicture(id: Self.pictureID(file), key: v.key, name: v.name, sheet: v.faceSheet == nil ? nil : true))
            }
        }
        for c in cards {
            guard let file = c.picture, !out.contains(where: { $0.id == Self.pictureID(file) }) else { continue }
            out.append(TablePicture(id: Self.pictureID(file), key: TableWire.worldKey(c.id), name: c.name))
        }
        return out
    }

    /// The world card of each look, by the look's key, for the ones the reader has.
    private func cardIDs(of looks: [VisualEntry], among cards: [WorldCard]) -> [String: String] {
        let known = Set(cards.map(\.id))
        return looks.reduce(into: [:]) { out, look in
            if let id = NamePages.entry(for: look, in: world)?.id, known.contains(id) { out[look.key] = id }
        }
    }

    /// The cards of who and where a picture shows: nil when the reader has none of them, and nothing about the rest.
    private static func cards(in p: Illustration, _ ids: [String: String]) -> [String]? {
        var out: [String] = []
        for key in p.cast + [p.place].compactMap({ $0 }) {
            if let id = ids[key], !out.contains(id) { out.append(id) }
        }
        return out.isEmpty ? nil : out
    }

    // MARK: Chapters

    private var finishedChapters: [Int] { CoverRules.finished(chapter: story.chapter, complete: story.chapterComplete) }

    /// The chapters begun, for a joined phone's contents.
    var tableChapters: [ChapterPages.Row] {
        ChapterPages.rows(chapter: story.chapter, complete: story.chapterComplete, pictures: illustrations, maySee: tableMaySee).map { row in
            var row = row
            row.cover = row.cover.map(Self.pictureID)
            return row
        }
    }

    /// The ids of the pictures on finished chapters' pages: any phone at the table may ask for them.
    var chapterPictures: Set<String> {
        let finished = Set(finishedChapters)
        let used = CoverRules.inUse(illustrations.filter { finished.contains($0.chapter) }, maySee: ChapterPages.shows(tableMaySee))
        return Set(used.map { Self.pictureID($0.file) })
    }

    /// A finished chapter's page for a reader with these cards, read from the story's files. Nil when the chapter isn't
    /// finished, or isn't any more by the time it has been read.
    func tableChapter(_ number: Int, cards: [WorldCard]) async -> TableChapter? {
        guard finishedChapters.contains(number) else { return nil }
        let story = story, store = store, names = tableSpeakers, maySee = tableMaySee
        let reading = await Task.detached(priority: .utility) {
            ChapterPages.read(number, of: story, store: store, names: names, maySee: maySee)
        }.value
        guard self.story.id == story.id, let page = chapterPage(number, reading: reading, names: names, maySee: maySee), !page.now else { return nil }
        return tableCopy(of: page, names: names, ids: cardIDs(of: looks(for: cards), among: cards))
    }

    /// Everything a finished chapter's page for the whole table hangs on besides its words, which stay as they are once
    /// it's finished. While these are the same, so is the page: a look at them costs far less than reading the chapter.
    func chapterMarks(cards: [WorldCard]) -> [Int: TableChapter] {
        let names = tableSpeakers, told = storySoFar, ids = cardIDs(of: looks(for: cards), among: cards)
        return finishedChapters.reduce(into: [:]) { out, n in
            guard let page = ChapterPages.page(n, chapter: story.chapter, complete: story.chapterComplete, pictures: illustrations,
                                               storySoFar: told, maySee: tableMaySee) else { return }
            var mark = tableCopy(of: page, names: names, ids: ids)
            mark.speakers = names
            out[n] = mark
        }
    }

    /// `ids`: the reader's cards, by look (cardIDs).
    private func tableCopy(of page: ChapterPages.Page, names: [String: String], ids: [String: String]) -> TableChapter {
        var copy = page
        copy.cover = page.cover.map(Self.pictureID)
        copy.scenes = page.scenes.map { ChapterPages.Scene(turn: $0.turn, file: Self.pictureID($0.file), words: $0.words) }
        // A choice shows the first line of its turn only, so only that goes.
        copy.choices = page.choices.map {
            ChapterPages.Choice(turn: $0.turn, words: $0.told, options: $0.options, chosen: $0.chosen, outcome: $0.outcome, instead: $0.instead)
        }
        let heard = Set(page.scenes.flatMap { $0.words?.speech ?? [] }.map(\.key))
        let speakers = names.filter { heard.contains($0.key) }
        return TableChapter(page: copy, speakers: speakers.isEmpty ? nil : speakers, shows: shows(on: page, ids: ids))
    }

    private func shows(on page: ChapterPages.Page, ids: [String: String]) -> [String: [String]]? {
        let files = Set(page.scenes.map(\.file))
        let out = illustrations.filter { files.contains($0.file) }
            .reduce(into: [String: [String]]()) { out, p in out[Self.pictureID(p.file)] = Self.cards(in: p, ids) }
        return out.isEmpty ? nil : out
    }
}
