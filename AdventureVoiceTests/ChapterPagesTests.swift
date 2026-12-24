import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A chapter's page: its words are the ones the player read, its pictures the ones in use, in story order. Names are
/// made up.
final class ChapterPagesTests: XCTestCase {
    private var folder: URL!
    private var store: StoryStore!

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("chapters-\(UUID().uuidString)")
        store = StoryStore(root: folder.appendingPathComponent("Stories"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func picture(_ chapter: Int, _ turn: Int, _ file: String, chosen: Bool = true, draft: Bool? = nil) -> Illustration {
        Illustration(chapter: chapter, turn: turn, scene: "SCENELINE", cast: ["hiddencast"], place: "hiddenplace", file: file,
                     backend: "test", chosen: chosen, draft: draft)
    }

    private let recap = StorySoFar.page(notes: "## Chapter log\n### Chapter 1\n- Kit leaves the mill.\n- The bridge falls.\n### Chapter 2\n- The ford.")

    private func page(_ n: Int, chapter: Int, complete: Bool = false, pictures: [Illustration] = [],
                      reading: ChapterPages.Reading? = nil) -> ChapterPages.Page? {
        ChapterPages.page(n, chapter: chapter, complete: complete, pictures: pictures, storySoFar: recap, reading: reading, maySee: ChapterPages.everything)
    }

    // MARK: Seen in

    /// The pictures in use that show a name, by chapter: none kept back, waiting to be kept, or from a chapter to come.
    func testSeenIn() {
        func shot(_ c: Int, _ t: Int, _ file: String, cast: [String] = [], place: String = "", draft: Bool? = nil) -> Illustration {
            Illustration(chapter: c, turn: t, scene: "", cast: cast, place: place, file: file, backend: "test", chosen: true, draft: draft)
        }
        let all = [shot(2, 3, "d", cast: ["kit"]), shot(1, 4, "b", cast: ["bram", "kit"]), shot(1, 0, "a", cast: ["kit"]),
                   shot(1, 6, "c", place: "kit"), shot(1, 7, "x", cast: ["bram"]), shot(1, 8, "y", cast: ["kit"], draft: true),
                   shot(3, 0, "z", cast: ["kit"])]
        let seen = ChapterPages.seenIn("kit", chapter: 2, pictures: all, maySee: ChapterPages.everything)
        XCTAssertEqual(seen.map(\.chapter), [1, 2])
        XCTAssertEqual(seen.first?.scenes.map(\.file), ["a", "b", "c"], "in story order")
        XCTAssertEqual(seen.first?.label(of: 1), "Chapter 1, picture 2 of 3")
        XCTAssertEqual(seen.last?.label(of: 0), "Chapter 2, its picture")
        let part = ChapterPages.seenIn("kit", chapter: 2, pictures: all) { $0.turn != 4 }
        XCTAssertEqual(part.first?.scenes.map(\.file), ["a", "c"], "a turn this phone may not see")
        XCTAssertTrue(ChapterPages.seenIn("nobody", chapter: 2, pictures: all, maySee: ChapterPages.everything).isEmpty)
    }

    // MARK: Rows

    func testRowsListEveryChapterAndTheOneBeingPlayedHasNoCover() {
        let pictures = [picture(1, 0, "a.jpg"), picture(1, 3, "b.jpg"), picture(3, 0, "c.jpg")]
        let rows = ChapterPages.rows(chapter: 3, complete: false, pictures: pictures, maySee: ChapterPages.everything)
        XCTAssertEqual(rows.map(\.number), [1, 2, 3])
        XCTAssertEqual(rows.map(\.now), [false, false, true])
        XCTAssertNotNil(rows[0].cover)
        XCTAssertNil(rows[1].cover)
        XCTAssertNil(rows[2].cover, "its cover comes when it's finished")
        XCTAssertEqual(rows.map(\.about), ["2 pictures", nil, "Now, 1 picture so far"])
        let done = ChapterPages.rows(chapter: 3, complete: true, pictures: pictures, maySee: ChapterPages.everything)
        XCTAssertEqual(done.map(\.now), [false, false, false])
        XCTAssertEqual(done.last?.cover, "c.jpg")
        XCTAssertEqual(ChapterPages.rows(chapter: 1, complete: false, pictures: [], maySee: ChapterPages.everything).map(\.about), ["Now"])
    }

    func testARowCountsOnlyPicturesInUse() {
        let pictures = [picture(1, 0, "old.jpg", chosen: false), picture(1, 0, "new.jpg"), picture(1, 2, "draft.jpg", chosen: false, draft: true)]
        XCTAssertEqual(ChapterPages.rows(chapter: 2, complete: false, pictures: pictures, maySee: ChapterPages.everything)[0].about, "1 picture")
    }

    // MARK: Pages

    func testAFinishedChapter() throws {
        let words = [0: ChapterPages.Words(body: "Rain falls on the mill. Kit waits."), 4: ChapterPages.Words(body: "The bridge groans.")]
        let p = try XCTUnwrap(page(1, chapter: 2, pictures: [picture(1, 4, "b.jpg"), picture(1, 0, "a.jpg"), picture(2, 0, "later.jpg")],
                                   reading: .init(chapter: 1, words: words, highlights: ["Lone wolf"])))
        XCTAssertEqual(p.title, "Chapter 1")
        XCTAssertEqual(p.happened, ["Kit leaves the mill.", "The bridge falls."])
        XCTAssertEqual(p.scenes.map(\.file), ["a.jpg", "b.jpg"], "in story order")
        XCTAssertEqual(p.scenes.map(\.words?.body), ["Rain falls on the mill. Kit waits.", "The bridge groans."])
        XCTAssertEqual(p.scenes[0].caption, "Rain falls on the mill.")
        XCTAssertEqual(p.highlights, ["Lone wolf"])
        XCTAssertEqual(p.place(of: .init(chapter: 1, turn: 4)), 1)
        XCTAssertNil(p.place(of: .init(chapter: 1, turn: 3)))
    }

    func testThePageShowsBeforeItsWordsAreRead() throws {
        let p = try XCTUnwrap(page(1, chapter: 2, pictures: [picture(1, 0, "a.jpg")]))
        XCTAssertEqual(p.cover, "a.jpg")
        XCTAssertEqual(p.scenes.count, 1)
        XCTAssertNil(p.scenes[0].words)
        XCTAssertNil(p.scenes[0].caption, "a picture whose turn can't be found shows alone, never with its scene line")
        // Another chapter's words don't land here.
        let other = try XCTUnwrap(page(1, chapter: 2, pictures: [picture(1, 0, "a.jpg")],
                                       reading: .init(chapter: 2, words: [0: .init(body: "Elsewhere.")], highlights: ["Not here"])))
        XCTAssertNil(other.scenes[0].words)
        XCTAssertTrue(other.highlights.isEmpty)
    }

    func testTheChapterBeingPlayedShowsOnlyItsPictures() throws {
        let p = try XCTUnwrap(page(2, chapter: 2, pictures: [picture(2, 0, "a.jpg")],
                                   reading: .init(chapter: 2, words: [0: .init(body: "The ford is high.")], highlights: ["Lone wolf"])))
        XCTAssertEqual(p.title, "Pictures so far")
        XCTAssertNil(p.cover)
        XCTAssertTrue(p.happened.isEmpty)
        XCTAssertTrue(p.highlights.isEmpty)
        XCTAssertEqual(p.scenes.first?.words?.body, "The ford is high.")
    }

    func testAChapterTheStorySteppedBackBeforeIsGone() {
        XCTAssertNotNil(page(3, chapter: 3))
        XCTAssertNil(page(3, chapter: 2))
        XCTAssertNil(page(0, chapter: 2))
    }

    func testAChapterWithNothingKept() throws {
        let p = try XCTUnwrap(ChapterPages.page(1, chapter: 2, complete: false, pictures: [], storySoFar: StorySoFar.page(notes: ""), maySee: ChapterPages.everything))
        XCTAssertTrue(p.isEmpty)
    }

    func testWhatAReaderMayNotSeeIsLeftOut() throws {
        let hidden = ChapterPages.Turn(chapter: 1, turn: 2)
        let pictures = [picture(1, 0, "a.jpg"), picture(1, 2, "private.jpg")]
        let maySee: ChapterPages.MaySee = { $0 != hidden }
        let p = try XCTUnwrap(ChapterPages.page(1, chapter: 2, complete: false, pictures: pictures, storySoFar: recap, maySee: maySee))
        XCTAssertEqual(p.scenes.map(\.file), ["a.jpg"])
        XCTAssertEqual(ChapterPages.rows(chapter: 2, complete: false, pictures: pictures, maySee: maySee)[0].about, "1 picture",
                       "no count tells of it either")
    }

    // MARK: Read from the story's files

    private func story(turns: [String], chapter: Int = 1, at now: Int = 2) -> StoryMeta {
        var s = store.createStory(title: "The Mill Road", bible: "# The Mill Road\n\nKit walks the road.\n\n## Chapter log\n### Chapter 1\n- Kit leaves the mill.")
        s.chapter = now
        store.save(s)
        var messages: [DMMessage] = []
        for t in turns { messages += [.table("Go on."), DMMessage(.dm, [.text(t)])] }
        store.saveMessages(messages, for: s, chapter: chapter)
        return s
    }

    func testTheWordsAreWhatPlayShowed() throws {
        let s = story(turns: ["The mill burns.\n\nA) Run\nB) Hide\nC) Shout\n\n[[scene: SCENELINE | cast: kit]]", "Kit runs."])
        let r = ChapterPages.read(1, of: s, store: store, names: [:], maySee: ChapterPages.everything)
        XCTAssertEqual(r.words.keys.sorted(), [0, 1])
        XCTAssertEqual(r.words[0]?.body, "The mill burns.", "no options and no scene line")
        XCTAssertEqual(r.words[1]?.body, "Kit runs.")
        XCTAssertTrue(r.highlights.isEmpty, "one player has nobody to be compared with")
    }

    // MARK: Choices

    private static let gate = "The gate is shut. Nobody looks up.\n\nA) Knock\nB) Climb\nC) Wait"

    /// The choices on chapter 1's page, from a conversation of the players' and the storyteller's messages in turn.
    private func choices(_ said: String..., maySee: @escaping ChapterPages.MaySee = ChapterPages.everything) -> [ChapterPages.Choice] {
        let s = story(turns: [])
        store.saveMessages(said.enumerated().map { i, t in i % 2 == 0 ? .table(t) : DMMessage(.dm, [.text(t)]) }, for: s, chapter: 1)
        return ChapterPages.read(1, of: s, store: store, names: [:], maySee: maySee).choices
    }

    func testAnOptionTakenIsMarked() throws {
        let all = choices("Begin Chapter 1", Self.gate, "Mira: B) Climb", "The wall is wet.\n\nA) Jump\nB) Hang on\nC) Shout")
        XCTAssertEqual(all.count, 1, "nobody has answered the last turn yet")
        let c = try XCTUnwrap(all.first)
        XCTAssertEqual(c.told, "The gate is shut.")
        XCTAssertEqual(c.options.map(\.text), ["Knock", "Climb", "Wait"])
        XCTAssertEqual(c.chosen, "B")
        XCTAssertNil(c.outcome)
        XCTAssertNil(c.instead)
    }

    func testALetterAloneTakesItsOption() throws {
        for said in ["b", "B.", "(B)", "Mira: B", "Mira: b) "] {
            let c = try XCTUnwrap(choices("Begin Chapter 1", Self.gate, said, "The wall is wet.").first)
            XCTAssertEqual(c.chosen, "B", said)
            XCTAssertNil(c.instead, said)
        }
        let own = try XCTUnwrap(choices("Begin Chapter 1", Self.gate, "Mira: B, but quietly", "The wall is wet.").first)
        XCTAssertNil(own.chosen)
        XCTAssertEqual(own.instead, "Mira: B, but quietly", "their own words stay as said")
    }

    func testAMoveOfTheirOwnIsShownAsTheySaidIt() throws {
        let c = try XCTUnwrap(choices("Begin Chapter 1", Self.gate, "Mira: I sing until someone opens.", "The gate opens.").first)
        XCTAssertNil(c.chosen)
        XCTAssertEqual(c.instead, "Mira: I sing until someone opens.")
    }

    /// The votes' cards aren't kept past their chapter, so a finished chapter goes by the message alone.
    func testAVoteSaysHowItWasSettled() throws {
        func vote(_ line: String) throws -> ChapterPages.Choice {
            try XCTUnwrap(choices("Begin Chapter 1", Self.gate, "[[party choice]] The table voted.\n" + line, "On it goes.").first)
        }
        let plain = try vote("The party attempts B) Climb.")
        XCTAssertEqual(plain.chosen, "B")
        XCTAssertEqual(plain.outcome, "The party goes with B.")
        let left = try vote("The party lets you pick.")
        XCTAssertNil(left.chosen)
        XCTAssertEqual(left.outcome, "The party lets the DM pick.")
        let own = try vote("The party attempts D) Bribe them (Ben's idea).")
        XCTAssertNil(own.chosen, "an option a player added isn't one of the storyteller's")
        XCTAssertEqual(own.outcome, "The party goes with D) Bribe them (Ben's idea).")
        for c in [plain, left, own] { XCTAssertNil(c.instead, "a vote never went another way") }
    }

    /// A question about the game doesn't use up the turn: its options still stand, and the next move answers them.
    func testAQuestionAboutTheGameLeavesTheOptionsStanding() throws {
        let all = choices("Begin Chapter 1", Self.gate, "Can I climb in the rain?", "[Yes, but slowly.]", "C) Wait", "Night falls.")
        XCTAssertEqual(all.map(\.chosen), ["C"])
        XCTAssertEqual(all.first?.turn.turn, 0)
        XCTAssertEqual(choices("Begin Chapter 1", Self.gate, "Can we stop here?", "[Shall I close the chapter?\nA) Yes\nB) No\nC) Later]", "A) Yes", "Night falls."), [],
                       "the answer was to the question about the game, not to the story's options")
    }

    func testTurnsThatWereNoChoiceForTheTableAreLeftOut() {
        XCTAssertEqual(choices("Begin Chapter 1", "Rain falls.", "I walk on.", "The road bends."), [], "no options")
        XCTAssertEqual(choices("Begin Chapter 1", "[[options: kit]]\nA) Knock\nB) Climb\nC) Wait\n\nThe gate is shut.", "A) Knock", "It opens."), [],
                       "options for one player")
        XCTAssertEqual(choices("Begin Chapter 1", "The gate is shut.\n\n[[options: kit]]\nA) Knock\nB) Climb\nA) Wait\nB) Leave\nC) Listen", "Mira: B) Leave", "It opens."), [],
                       "some had their own")
        XCTAssertEqual(choices("Begin Chapter 1", "The gate is shut.\n\n[[reconcile: kit, mira]] What do you make of it?\nA) Knock\nB) Climb\nC) Wait", "A) Knock", "It opens."), [],
                       "a moment for two")
        XCTAssertEqual(choices("Begin Chapter 1", Self.gate + "\n\n[[snap]]", "A) Knock", "It opens."), [], "one player's call")
        XCTAssertEqual(choices("Begin Chapter 1", Self.gate, "Moves this round:\nKit: knocks\nBram: waits", "It opens."), [],
                       "everyone made their own move")
        XCTAssertEqual(choices("Begin Chapter 1", Self.gate, "[[skip]] Move past this.", "Morning comes."), [], "a moment someone asked to skip")
    }

    /// That someone answered in secret is itself a secret: the turn leaves no row, not even an unanswered one.
    func testAChoiceAnsweredInSecretLeavesNoTrace() {
        XCTAssertEqual(choices("Begin Chapter 1", Self.gate, "[[secret from Ana]] Kit does this in secret: B) Climb", "The gate opens."), [])
    }

    func testAChoiceThisReaderMayNotSeeIsLeftOut() {
        let all = choices("Begin Chapter 1", Self.gate, "A) Knock", "It opens.\n\nA) Enter\nB) Leave\nC) Listen", "B) Leave", "The road again.",
                          maySee: { $0.turn != 0 })
        XCTAssertEqual(all.map(\.chosen), ["B"])
    }

    func testAFinishedChapterListsItsChoicesAndTheOneBeingPlayedDoesNot() throws {
        let c = ChapterPages.Choice(turn: .init(chapter: 2, turn: 0), words: "The gate is shut.", options: [TurnOption(letter: "A", text: "Knock")], chosen: "A")
        let reading = ChapterPages.Reading(chapter: 2, choices: [c])
        XCTAssertEqual(try XCTUnwrap(page(2, chapter: 2, complete: true, reading: reading)).choices, [c])
        XCTAssertEqual(try XCTUnwrap(page(2, chapter: 2, reading: reading)).choices, [])
        XCTAssertEqual(try XCTUnwrap(page(1, chapter: 2, reading: reading)).choices, [], "another chapter's")
        XCTAssertFalse(ChapterPages.Page(chapter: 2, now: false, choices: [c]).isEmpty)
    }

    func testTheCardCountsPicturesAndChoices() {
        XCTAssertEqual(ChapterPages.counts(pictures: 12, choices: 9), "12 pictures, 9 choices")
        XCTAssertEqual(ChapterPages.counts(pictures: 1, choices: 1), "1 picture, 1 choice")
        XCTAssertEqual(ChapterPages.counts(pictures: 0, choices: 2), "2 choices")
        XCTAssertEqual(ChapterPages.counts(pictures: 3, choices: 0), "3 pictures")
        XCTAssertNil(ChapterPages.counts(pictures: 0, choices: 0))
    }

    func testAChapterFromTheFilesLeavesOutLostPictures() throws {
        let s = story(turns: ["The mill burns.", "Kit runs."])
        try Data([1]).write(to: store.artDir(s).appendingPathComponent("kept.jpg"))
        store.saveIllustrations([picture(1, 0, "kept.jpg"), picture(1, 1, "lost.jpg")], for: s)
        let found = ChapterPages.fromFiles(1, of: s, store: store, maySee: ChapterPages.everything)
        let p = try XCTUnwrap(found.page)
        XCTAssertEqual(p.scenes.map(\.file), ["kept.jpg"])
        XCTAssertEqual(p.scenes.first?.words?.body, "The mill burns.")
        XCTAssertEqual(p.happened, ["Kit leaves the mill."])
        XCTAssertNil(ChapterPages.fromFiles(3, of: s, store: store, maySee: ChapterPages.everything).page)
    }

    func testAnUnknownSpeakerStaysNameless() throws {
        let s = story(turns: ["{mira}\u{201C}Wait.\u{201D}{narrator} The door shuts."])
        func speakers(_ names: [String: String]) throws -> [String] {
            try XCTUnwrap(ChapterPages.read(1, of: s, store: store, names: names, maySee: ChapterPages.everything).words[0]).speech.map(\.key)
        }
        XCTAssertEqual(try speakers([:]), ["?1"])
        XCTAssertEqual(try speakers(["mira": "Mira"]), ["mira"])
    }

    func testHighlightsOfATableAndOfAChapterTheLogHasPartlyLost() {
        let s = story(turns: ["The mill burns.", "Kit runs."])
        let kit = PartyPlayer(name: "Ana", character: "Kit"), bram = PartyPlayer(name: "Bo", character: "Bram")
        var party = Party()
        party.players = [kit, bram]
        store.saveParty(party, for: s)
        var log: [TableEvent] = []
        for turn in [1, 3] {
            log += [TableEvent(chapter: 1, turn: turn, kind: .vote, player: kit.id, text: "choice", detail: "A"),
                    TableEvent(chapter: 1, turn: turn, kind: .vote, player: bram.id, text: "choice", detail: "C"),
                    TableEvent(chapter: 1, turn: turn, kind: .decided, player: nil, text: "Run", detail: "A")]
        }
        XCTAssertTrue(Crawl.holds(log, chapter: 1))
        store.saveEvents(log, for: s)
        XCTAssertEqual(ChapterPages.read(1, of: s, store: store, names: [:], maySee: ChapterPages.everything).highlights,
                       Crawl.awards(log, chapter: 1) { party.player($0)?.name })
        XCTAssertFalse(Crawl.awards(log, chapter: 1) { party.player($0)?.name }.isEmpty)
        // A full log: the chapter it begins in may have lost some, a later one hasn't.
        let full = log + (0..<TableLog.kept).map { TableEvent(chapter: 2, turn: $0, kind: .vote, player: kit.id, text: "choice", detail: "A") }
        XCTAssertFalse(Crawl.holds(full, chapter: 1))
        XCTAssertTrue(Crawl.holds(full, chapter: 2))
        store.saveEvents(full, for: s)
        XCTAssertTrue(ChapterPages.read(1, of: s, store: store, names: [:], maySee: ChapterPages.everything).highlights.isEmpty, "left out, not told wrong")
        // Stepping back makes that log shorter. The half chapter doesn't pass for a whole one then.
        let back = TableLog.steppedBack(full, chapter: 2, turn: 10)
        XCTAssertEqual(back.count, 10)
        store.saveEvents(back, for: s)
        XCTAssertTrue(ChapterPages.read(1, of: s, store: store, names: [:], maySee: ChapterPages.everything).highlights.isEmpty)
    }

    /// An older build's lore says which names are hidden only once it has been moved over, and Home moves nothing.
    func testHomeNamesNobodyInAStoryThatStillHasItsOldLore() throws {
        let s = story(turns: ["{mira}\u{201C}Wait.\u{201D}{narrator} The door shuts."])
        store.saveVisualGuide(VisualGuide(style: "", entries: [VisualEntry(key: "mira", kind: "character", name: "Mira", look: "a smith")]), for: s)
        func names() -> [String: String] { ChapterPages.fromFiles(1, of: s, store: store, maySee: ChapterPages.everything).names }
        XCTAssertEqual(names(), ["mira": "Mira"])
        try JSONEncoder().encode([LoreEntry(term: "Mira", description: "The smith.")]).write(to: store.loreURL(for: s))
        XCTAssertEqual(names(), [:])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.loreURL(for: s).path), "reading a page writes nothing")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.worldURL(for: s).path))
        _ = store.world(for: s)                                             // the story is opened
        XCTAssertEqual(names(), ["mira": "Mira"])
    }

    /// The chapter being played is on the Play screen: its page never asks for the DM's notes.
    func testTheChapterBeingPlayedDoesNotReadTheNotes() {
        var asked = 0
        func notes() -> StorySoFar.Page { asked += 1; return recap }
        _ = ChapterPages.page(2, chapter: 2, complete: false, pictures: pictures, storySoFar: notes(), maySee: ChapterPages.everything)
        XCTAssertEqual(asked, 0)
        _ = ChapterPages.page(1, chapter: 2, complete: false, pictures: pictures, storySoFar: notes(), maySee: ChapterPages.everything)
        XCTAssertEqual(asked, 1)
    }

    func testALongChapterReadsQuickly() {
        let long = Array(repeating: "Rain falls on the mill road and Kit walks on through the dark, counting the lamps as they go out. ", count: 8).joined()
        let s = story(turns: (0..<150).map { "Turn \($0). \(long)\n\nA) Walk\nB) Rest\nC) Turn back" })
        let kit = PartyPlayer(name: "Ana", character: "Kit"), bram = PartyPlayer(name: "Bo", character: "Bram")
        var party = Party()
        party.players = [kit, bram]
        store.saveParty(party, for: s)
        store.saveEvents((0..<TableLog.kept - 1).map { i in
            TableEvent(chapter: 1, turn: i / 17, kind: .vote, player: i % 2 == 0 ? kit.id : bram.id, text: "choice", detail: i % 3 == 0 ? "A" : "B")
        }, for: s)
        let began = Date()
        let r = ChapterPages.read(1, of: s, store: store, names: [:], maySee: ChapterPages.everything)
        XCTAssertEqual(r.words.count, 150)
        XCTAssertLessThan(Date().timeIntervalSince(began), 3)
    }
}
