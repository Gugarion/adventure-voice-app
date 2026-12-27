import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What phones say to each other is plain data in the shared rules, so a phone of any kind reads it the same.
final class TableWireTests: XCTestCase {
    func testAMessageSurvivesTheTrip() throws {
        let player = UUID()
        let data = try XCTUnwrap(TableWire.encode(.claim(player)))
        guard case .claim(let back)? = TableWire.decode(data) else { return XCTFail("not read back as a claim") }
        XCTAssertEqual(back, player)
    }

    func testOnlyAHostThatOpensSealedMovesGetsThem() {
        XCTAssertTrue(TableWire.hostOpensMoves(TableWire.version))
        XCTAssertTrue(TableWire.hostOpensMoves(14))
        XCTAssertFalse(TableWire.hostOpensMoves(13))
        XCTAssertFalse(TableWire.hostOpensMoves(nil))
    }

    func testNonsenseIsRefusedNotMisread() {
        XCTAssertNil(TableWire.decode(Data("{\"no-such-message\":{}}".utf8)))
        XCTAssertNil(TableWire.decode(Data()))
    }

    func testVoiceDataKeepsItsShape() throws {
        let voice = VoiceProfile(engine: .kokoro, voice: "af_heart", speed: 1.1, pitch: 0.9, style: "")
        let set = TableVoiceSet(locked: true, narrator: voice, characters: ["mara": voice], names: ["mara": "Mara"], clips: [])
        XCTAssertEqual(try JSONDecoder().decode(TableVoiceSet.self, from: JSONEncoder().encode(set)), set)
    }

    // MARK: Chapter pages on joined phones

    func testOnlyAHostThatSendsChaptersIsAskedForThem() {
        XCTAssertTrue(TableWire.hostSendsChapters(TableWire.version))
        XCTAssertTrue(TableWire.hostSendsChapters(15))
        XCTAssertFalse(TableWire.hostSendsChapters(14))
        XCTAssertFalse(TableWire.hostSendsChapters(nil))
    }

    private func turn(_ n: Int) -> ChapterPages.Turn { ChapterPages.Turn(chapter: 1, turn: n) }

    func testAChapterSurvivesTheTrip() throws {
        let page = ChapterPages.Page(chapter: 1, now: false, cover: "p0", happened: ["The bridge fell."],
                                     scenes: [ChapterPages.Scene(turn: turn(0), file: "p0", words: .init(body: "Mara waits.", speech: [SpeechMark(key: "mara", start: 0, length: 4)]))],
                                     choices: [ChapterPages.Choice(turn: turn(0), words: "Mara waits.", options: [TurnOption(letter: "A", text: "Wait")], chosen: "A")],
                                     highlights: ["Ana: the lone wolf"])
        let chapter = TableChapter(page: page, speakers: ["mara": "Mara"], shows: ["p0": ["mara"]])
        let data = try XCTUnwrap(TableWire.encode(.chapter(chapter)))
        guard case .chapter(let back)? = TableWire.decode(data) else { return XCTFail("not read back as a chapter") }
        XCTAssertEqual(back, chapter)
        XCTAssertEqual(back.pictures, [TablePicture(id: "p0", chapter: 1, turn: 0, shows: ["mara"])])
        let asked = try XCTUnwrap(TableWire.encode(.wantChapter(3)))
        guard case .wantChapter(let n)? = TableWire.decode(asked) else { return XCTFail("not read back as a request") }
        XCTAssertEqual(n, 3)
    }

    /// A state from an older host names no turn and no chapters, and its pictures have no place.
    func testAnOlderHostsStateStillReads() throws {
        var state = TableState(storyID: UUID(), title: "The Lantern Road", chapter: 2, entries: [], live: "", busy: false, seats: [], mode: .narrative,
                               spotlight: nil, reaction: nil, you: nil, yourMove: nil, skipVote: nil)
        state.turn = 4
        state.chapters = [ChapterPages.Row(number: 1, now: false, cover: "p0", pictures: 2)]
        state.pictures = [TablePicture(id: "p9", entry: 7, chapter: 2, turn: 4, shows: ["mara"])]
        let new = try JSONEncoder().encode(state)
        let back = try JSONDecoder().decode(TableState.self, from: new)
        XCTAssertEqual(back.turn, 4)
        XCTAssertEqual(back.chapters, state.chapters)
        XCTAssertEqual(back.pictures, state.pictures)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: new) as? [String: Any])
        old["turn"] = nil
        old["chapters"] = nil
        old["pictures"] = [["id": "p9", "entry": 7] as [String: Any]]
        let read = try JSONDecoder().decode(TableState.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(read.turn)
        XCTAssertNil(read.chapters)
        XCTAssertEqual(read.pictures, [TablePicture(id: "p9", entry: 7)])
    }

    /// Typed words go back to their player when a message can't be used, whichever message held them.
    func testEveryMessageWithTypedWordsHandsThemBack() {
        let bond = UUID().uuidString
        XCTAssertEqual(TableMessage.limits(dials: ["gore": 1], hardLines: "No spiders", autopilot: " Keeps back ").words, "No spiders\nKeeps back")
        XCTAssertEqual(TableMessage.arc(ArcCard(want: "Home", line: "Never steals", bonds: [bond: "Owes her"])).words, "Home\nNever steals\nOwes her")
        XCTAssertEqual(TableMessage.faceSource(ofPlayer: true, about: "Curly hair").words, "Curly hair")
        XCTAssertEqual(TableMessage.choice(.add("Swim")).words, "Swim")
        XCTAssertNil(TableMessage.limits(dials: ["gore": 1], hardLines: "", autopilot: "").words)
        XCTAssertNil(TableMessage.arc(nil).words)
        XCTAssertNil(TableMessage.skip.words)
    }

    /// A very long chapter's page still fits in one record at a table in iCloud: 150 turns, a third of them pictured.
    func testALongChaptersPageStaysSmall() throws {
        let words = (0..<150).map { "word\($0 % 9)" }.joined(separator: " ")
        let speech = (0..<8).map { SpeechMark(key: "mara", start: $0 * 40, length: 30) }
        let options = ["A", "B", "C"].map { TurnOption(letter: $0, text: "Walk on along the river until the lights are gone") }
        let page = ChapterPages.Page(chapter: 1, now: false, cover: "p0", happened: (0..<12).map { "Line \($0): the travellers cross another bridge before dark." },
                                     scenes: (0..<50).map { ChapterPages.Scene(turn: turn($0 * 3), file: UUID().uuidString, words: .init(body: words, speech: speech)) },
                                     choices: (0..<150).map {
                                         ChapterPages.Choice(turn: turn($0), words: "The river bends once more, and the lights go out.", options: options, chosen: "B",
                                                             outcome: "The table chose B, 2 of 3 votes.")
                                     })
        let size = try XCTUnwrap(TableWire.encode(.chapter(TableChapter(page: page, speakers: ["mara": "Mara"])))).count
        XCTAssertLessThan(size, CloudRules.inlineLimit, "\(size) bytes")
    }

    /// Phones keep pages and hosts leave them in iCloud, so one from the first version that had them must always open.
    func testAPageFromTheFirstVersionStillOpens() throws {
        let page = """
            {"page": {"chapter": 2, "now": false, "cover": "p1", "happened": ["Kit crosses the river."],
             "scenes": [{"turn": {"chapter": 2, "turn": 3}, "file": "p1",
                         "words": {"body": "The river rises.", "speech": [{"k": "mara", "s": 0, "n": 9}]}},
                        {"turn": {"chapter": 2, "turn": 5}, "file": "p2"}],
             "choices": [{"turn": {"chapter": 2, "turn": 4}, "words": "The bridge sways.",
                          "options": [{"letter": "A", "text": "Cross it"}], "chosen": "A", "outcome": "The table chose A, 2 of 3 votes."},
                         {"turn": {"chapter": 2, "turn": 6}, "words": "It holds.", "options": [], "instead": "I swim"}],
             "highlights": ["Lone wolf: Mira"]},
             "speakers": {"mara": "Mara"}, "shows": {"p1": ["kit"]}}
            """
        let c = try JSONDecoder().decode(TableChapter.self, from: Data(page.utf8))
        XCTAssertEqual(c.page.scenes.map(\.file), ["p1", "p2"])
        XCTAssertEqual(c.page.scenes.first?.words?.speech.map(\.key), ["mara"])
        XCTAssertEqual(c.page.choices.map(\.chosen), ["A", nil])
        XCTAssertEqual(c.shows, ["p1": ["kit"]])
        let row = try JSONDecoder().decode(ChapterPages.Row.self, from: Data(#"{"number": 2, "now": false, "pictures": 4}"#.utf8))
        XCTAssertEqual(row, ChapterPages.Row(number: 2, now: false, pictures: 4))
    }

    // MARK: Phones on different builds

    func testAPhoneTellsItsVersionWithItsToken() {
        let seated = TableWire.readJoinContext(TableWire.joinContext(token: "screen-AB-12", host: 15))
        XCTAssertEqual(seated.version, TableWire.version)
        XCTAssertEqual(seated.token, "screen-AB-12")
        let new = TableWire.readJoinContext(TableWire.joinContext(token: nil, host: 15))
        XCTAssertEqual(new.version, TableWire.version)
        XCTAssertNil(new.token)
    }

    /// A host from before versions were told knows only the bare token, and phones from then send only that.
    func testTheBareTokenStillWorksBothWays() {
        XCTAssertEqual(TableWire.joinContext(token: "AB-12", host: nil), Data("AB-12".utf8))
        XCTAssertNil(TableWire.joinContext(token: nil, host: nil))
        let old = TableWire.readJoinContext(Data("AB-12".utf8))
        XCTAssertNil(old.version)
        XCTAssertEqual(old.token, "AB-12")
        let none = TableWire.readJoinContext(nil)
        XCTAssertNil(none.version)
        XCTAssertNil(none.token)
    }

    func testOnlyWhatIsBelowTheFloorIsTurnedAway() {
        XCTAssertTrue(TableWire.canPlay(nil), "today's builds don't say, and still play")
        XCTAssertTrue(TableWire.canPlay(TableWire.version))
        XCTAssertFalse(TableWire.canPlay(nil, floor: 16))
        XCTAssertFalse(TableWire.canPlay(15, floor: 16))
        XCTAssertTrue(TableWire.canPlay(16, floor: 16))
        XCTAssertTrue(TableWire.canPlay(17, floor: 16), "a newer one decides for itself")
    }

    func testWhatAPlayerWroteCanGoBackToThem() {
        XCTAssertEqual(TableMessage.say("I wave").words, "I wave")
        XCTAssertEqual(TableMessage.choice(.meanwhile("I keep watch")).words, "I keep watch")
        XCTAssertNil(TableMessage.choice(.meanwhile("")).words)
        XCTAssertNil(TableMessage.present(true).words)
    }
}
