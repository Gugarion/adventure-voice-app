import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What a joined phone shows of a story's chapters from what it has (Core/KeptPictures.swift).
final class KeptPicturesTests: XCTestCase {
    private func kept(_ id: String, _ chapter: Int? = nil, _ turn: Int? = nil, caption: String? = nil, shows: [String]? = nil, saved: Double = 0) -> KeptPicture {
        KeptPicture(id: id, caption: caption, saved: Date(timeIntervalSince1970: saved), chapter: chapter, turn: turn, shows: shows)
    }

    private func told(_ id: String, _ chapter: Int?, _ turn: Int?, entry: Int? = nil, shows: [String]? = nil) -> TablePicture {
        TablePicture(id: id, entry: entry, chapter: chapter, turn: turn, shows: shows)
    }

    private func chapter(_ number: Int, _ files: [String], cover: String? = nil) -> TableChapter {
        TableChapter(page: ChapterPages.Page(chapter: number, now: false, cover: cover, scenes: files.enumerated().map {
            ChapterPages.Scene(turn: .init(chapter: number, turn: $0.offset), file: $0.element, words: .init(body: "Turn \($0.offset)."))
        }), shows: files.first.map { [$0: ["kit"]] })
    }

    // MARK: Keeping up with the host

    func testAKeptPictureGetsItsPlaceFromTheHost() {
        let now = KeptPictures.settle([kept("a")], chapter: 2, turn: 3, pictures: [told("a", 2, 1, shows: ["kit"])], covers: [])
        XCTAssertEqual(now.kept, [kept("a", 2, 1, shows: ["kit"])])
        XCTAssertEqual(now.gone, [])
    }

    /// A scene picture can be in the host's list as the one a look was taken from, or from an older host: neither says
    /// where it belongs.
    func testAListingWithoutAPlaceLeavesThePlaceAlone() {
        let mine = [kept("a", 2, 1, shows: ["kit"])]
        var look = told("a", nil, nil)
        look.key = "kit"
        for listed in [look, told("a", nil, nil, entry: 3)] {
            XCTAssertEqual(KeptPictures.settle(mine, chapter: 2, turn: 6, pictures: [listed], covers: []).kept, mine)
        }
    }

    /// The host names the latest turns' pictures only, so an older one it doesn't name isn't gone.
    func testOnlyARepaintedOrTakenBackPictureGoes() {
        let mine = [kept("before", 2, 0), kept("repainted", 2, 4), kept("same", 2, 5), kept("undone", 2, 9), kept("later", 3, 0), kept("finished", 1, 7),
                    KeptPicture(id: "sheet", key: "kit", name: "Kit"), kept("unplaced")]
        let now = KeptPictures.settle(mine, chapter: 2, turn: 6, pictures: [told("new", 2, 4), told("same", 2, 5)], covers: [])
        XCTAssertEqual(now.gone, ["repainted", "undone", "later"])
        XCTAssertEqual(now.kept.map(\.id), ["before", "same", "finished", "sheet", "unplaced"])
    }

    func testAChapterThatHasntBegunKeepsNothing() {
        XCTAssertEqual(KeptPictures.settle([kept("a", 2, 0)], chapter: 2, turn: -1, pictures: [], covers: []).gone, ["a"])
    }

    func testAnOlderHostRemovesNothing() {
        let mine = [kept("a", 2, 9), kept("b")]
        XCTAssertEqual(KeptPictures.settle(mine, chapter: 1, turn: nil, pictures: [told("c", nil, nil, entry: 4)], covers: []).kept, mine)
    }

    /// The table in iCloud may have been written before a picture that came from the same host nearby.
    func testAnOldTableDoesntRemoveANewerPicture() {
        let mine = [kept("new", 2, 5, saved: 200), kept("old", 2, 6, saved: 50)]
        let now = KeptPictures.settle(mine, chapter: 2, turn: 4, pictures: [], covers: [], written: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(now.gone, ["old"])
        XCTAssertEqual(now.kept.map(\.id), ["new"])
    }

    /// A cover fetched for the contents has a chapter but no turn until its page comes.
    func testACoverStaysWhileItIsOne() {
        let mine = [kept("cover", 1), kept("was", 1)]
        XCTAssertEqual(KeptPictures.settle(mine, chapter: 3, turn: 0, pictures: [], covers: ["cover"]).gone, ["was"])
    }

    func testAPagesPicturesAreTheChapters() {
        let now = KeptPictures.settle([kept("a", 1), kept("old", 1, 4), kept("b"), kept("other", 2, 0)], page: chapter(1, ["a", "b"]))
        XCTAssertEqual(now.kept, [kept("a", 1, 0, shows: ["kit"]), kept("b", 1, 1), kept("other", 2, 0)])
        XCTAssertEqual(now.gone, ["old"])
    }

    func testPagesPastWhatTheHostHasGo() {
        let rows = [ChapterPages.Row(number: 1, now: false), ChapterPages.Row(number: 2, now: true)]
        let pages = [3: Date(timeIntervalSince1970: 200), 1: Date(timeIntervalSince1970: 50), 2: Date(timeIntervalSince1970: 50)]
        XCTAssertEqual(KeptPictures.steppedPast(pages, rows: rows), [2, 3], "a chapter being played again has no page")
        XCTAssertEqual(KeptPictures.steppedPast(pages, rows: nil), [], "an older host doesn't say")
        XCTAssertEqual(KeptPictures.steppedPast(pages, rows: rows, written: Date(timeIntervalSince1970: 100)), [2],
                       "a table from before a page came doesn't take it away")
    }

    func testAnOldPageDoesntRemoveANewerPicture() {
        let mine = [kept("new", 1, 5, saved: 200), kept("old", 1, 6, saved: 50)]
        let now = KeptPictures.settle(mine, page: chapter(1, ["a"]), written: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(now.gone, ["old"])
        XCTAssertEqual(now.kept.map(\.id), ["new"])
    }

    // MARK: Its pages

    func testWhatAPhoneShowsForAChapter() {
        let rows = [ChapterPages.Row(number: 1, now: false), ChapterPages.Row(number: 2, now: true)]
        func shown(_ n: Int, kept: Bool = false, reachable: Bool = true, rows told: [ChapterPages.Row]?) -> KeptPictures.Shown {
            KeptPictures.shown(n, playing: 2, rows: told, kept: kept, reachable: reachable)
        }
        XCTAssertEqual(shown(2, rows: rows), .soFar)
        XCTAssertEqual(shown(1, kept: true, reachable: false, rows: rows), .page)
        XCTAssertEqual(shown(1, rows: rows), .coming)
        XCTAssertEqual(shown(1, reachable: false, rows: rows), .away)
        XCTAssertEqual(shown(3, kept: true, rows: rows), .gone, "the story stepped back before it")
        XCTAssertEqual(shown(2, rows: nil), .soFar)
        XCTAssertEqual(shown(1, rows: nil), .gone, "an older host has no pages to send")
    }

    func testAnOlderHostsContentsAreTheChapterInPlay() {
        let page = ChapterPages.Page(chapter: 4, now: true, scenes: [ChapterPages.Scene(turn: .init(chapter: 4, turn: 0), file: "a")])
        XCTAssertEqual(KeptPictures.rows(nil, soFar: page), [ChapterPages.Row(number: 4, now: true, pictures: 1)])
        let told = [ChapterPages.Row(number: 1, now: false, cover: "c", pictures: 9)]
        XCTAssertEqual(KeptPictures.rows(told, soFar: page), told)
    }

    func testTheChapterInPlayShowsThePicturesHere() {
        let entries = [TableEntry(id: 0, dm: true, text: "Rain falls."), TableEntry(id: 1, dm: false, text: "I run."), TableEntry(id: 2, dm: true, text: "")]
        let mine = [kept("early", 2, 0, caption: "The gate opens. Nobody is there."), kept("other", 1, 0), kept("rain", 2, 1)]
        let page = KeptPictures.soFar(chapter: 2, entries: entries, pictures: [told("rain", 2, 1, entry: 0), told("silent", 2, 2, entry: 2), told("missing", 2, 3, entry: 2)],
                                      kept: mine) { $0 != "missing" }
        XCTAssertTrue(page.now)
        XCTAssertEqual(page.scenes.map(\.file), ["early", "rain", "silent"])
        XCTAssertEqual(page.scenes.map { $0.words?.body }, ["The gate opens.", "Rain falls.", nil])
    }

    /// An older host doesn't number its turns, so the pictures go by their rows in the story.
    func testAnOlderHostsPicturesKeepTheStorysOrder() {
        let entries = [TableEntry(id: 3, dm: true, text: "One."), TableEntry(id: 5, dm: true, text: "Two.")]
        let page = KeptPictures.soFar(chapter: 1, entries: entries, pictures: [told("b", nil, nil, entry: 5), told("a", nil, nil, entry: 3)], kept: []) { _ in true }
        XCTAssertEqual(page.scenes.map(\.file), ["a", "b"])
        XCTAssertEqual(page.scenes.map { $0.words?.body }, ["One.", "Two."])
    }

    func testAChapterWithoutItsPageShowsThePicturesHere() {
        let long = String(repeating: "word ", count: 40)
        let mine = [kept("b", 1, 6, caption: String(long.prefix(KeptPictures.captionLength))), kept("a", 1, 2, caption: "The mill burns. Run."),
                    kept("cover", 1), kept("c", 1, 7), kept("elsewhere", 2, 0)]
        let page = KeptPictures.alone(1, kept: mine) { $0 != "c" }
        XCTAssertEqual(page?.scenes.map(\.file), ["a", "b"])
        XCTAssertEqual(page?.now, false)
        XCTAssertEqual(page?.scenes.first?.words?.body, "The mill burns.")
        XCTAssertEqual(page?.scenes.last?.words?.body.hasSuffix("…"), true, "the kept words stop partway")
        XCTAssertNil(KeptPictures.alone(3, kept: mine) { _ in true })
    }

    func testAPageShowsOnlyThePicturesHere() {
        let c = chapter(1, ["a", "b"], cover: "b")
        let part = KeptPictures.page(c) { $0 == "a" }
        XCTAssertEqual(part.page.scenes.map(\.file), ["a"])
        XCTAssertNil(part.page.cover)
        XCTAssertTrue(part.more)
        let all = KeptPictures.page(c) { _ in true }
        XCTAssertEqual(all.page, c.page)
        XCTAssertFalse(all.more)
    }

    func testANamesPicturesByChapter() {
        let mine = [kept("one", 1, 3, shows: ["kit"]), kept("two", 1, 0, shows: ["kit", "mira"]), kept("not", 1, 1, shows: ["mira"]), kept("unplaced", shows: ["kit"]),
                    kept("away", 1, 5, shows: ["kit"])]
        let found = KeptPictures.seenIn("kit", pictures: [told("now", 2, 0, shows: ["kit"]), told("mill", 2, 1)], kept: mine) { $0 != "away" }
        XCTAssertEqual(found.map(\.chapter), [1, 2])
        XCTAssertEqual(found.map { $0.scenes.map(\.file) }, [["two", "one"], ["now"]])
        XCTAssertTrue(KeptPictures.seenIn("nobody", pictures: [], kept: mine) { _ in true }.isEmpty)
    }

    func testEarlierPicturesAreTheOnesNobodyPlaced() {
        let mine = [kept("late", saved: 9), kept("early", saved: 1), kept("placed", 1, 0), kept("named", saved: 3), KeptPicture(id: "sheet", key: "kit", name: "Kit")]
        XCTAssertEqual(KeptPictures.earlier(mine, pictures: [told("named", nil, nil, entry: 2)]).map(\.id), ["early", "late"])
    }

    /// A phone's own list from before pictures had a place still reads.
    func testAnOlderListReads() throws {
        let old = Data(#"[{"id":"a","caption":"Rain.","saved":0}]"#.utf8)
        let list = try JSONDecoder().decode([KeptPicture].self, from: old)
        XCTAssertEqual(list.first?.id, "a")
        XCTAssertNil(list.first?.chapter)
    }
}
