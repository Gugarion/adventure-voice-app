import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Which picture tops the Play screen, for which part of the story, and how tall it is.
final class SceneStageRulesTests: XCTestCase {
    private typealias R = SceneStageRules

    /// Opening turn, then a move and a turn, twice. Rows 0...4, DM turns 0, 1 and 2.
    private let sections = R.sections([
        R.Row(id: 0, isDM: true, turn: 0), R.Row(id: 1, isDM: false), R.Row(id: 2, isDM: true, turn: 1),
        R.Row(id: 3, isDM: false), R.Row(id: 4, isDM: true, turn: 2),
    ])

    func testATurnTakesTheMovesThatLedToIt() {
        XCTAssertEqual(sections.map(\.rows), [[0], [1, 2], [3, 4]])
    }

    func testWaitingMovesBelongToTheLastTurn() {
        let s = R.sections([R.Row(id: 0, isDM: true, turn: 0), R.Row(id: 1, isDM: false)])
        XCTAssertEqual(s.map(\.rows), [[0, 1]])
        XCTAssertTrue(R.sections([R.Row(id: 0, isDM: false)]).isEmpty)
    }

    func testATurnThisPhoneMayNotReadNeverGivesItsPicture() {
        let s = R.sections([R.Row(id: 0, isDM: true, turn: 0), R.Row(id: 1, isDM: true, turn: 1, hasWords: false),
                            R.Row(id: 2, isDM: true, turn: 2)])
        XCTAssertEqual(s.map(\.id), [0, 2])
        XCTAssertEqual(R.pictureTurn(for: s[1], in: s, pictured: [0, 1].contains), 0)
    }

    private func current(_ reports: [Int: R.Side], atTop: Bool = false, atBottom: Bool = false) -> Int? {
        R.current(sections, reports: reports, atTop: atTop, atBottom: atBottom)?.id
    }

    func testTheLastRowPastTheLineIsBeingRead() {
        XCTAssertEqual(current([0: .passed, 1: .passed, 2: .below, 3: .below, 4: .below]), 2)
        XCTAssertEqual(current([0: .passed, 1: .below, 2: .below, 3: .below, 4: .below]), 0)
        XCTAssertEqual(current([0: .passed, 1: .passed, 2: .passed, 3: .below, 4: .below]), 2)
        XCTAssertEqual(current([0: .below, 1: .below, 2: .below, 3: .below, 4: .below]), 0)
    }

    func testAShortTurnAtEitherEndIsReachable() {
        XCTAssertEqual(current([0: .passed, 1: .passed, 2: .passed, 3: .below, 4: .below], atBottom: true), 4)
        XCTAssertEqual(current([0: .passed, 1: .passed, 2: .passed, 3: .below, 4: .below], atTop: true), 0)
        // The whole story fits on the screen: the latest turn.
        XCTAssertEqual(current([0: .passed, 1: .passed, 2: .passed, 3: .below, 4: .below], atTop: true, atBottom: true), 4)
    }

    func testBeforeAnyReportItsTheLatestTurn() {
        XCTAssertEqual(current([:]), 4)
        XCTAssertEqual(current([99: .passed], atTop: true), 4)      // a row since undone
        XCTAssertNil(R.current([], reports: [0: .passed], atTop: true, atBottom: true))
    }

    func testTheEndsOfTheStory() {
        // The story shows from 300 to 800.
        func ends(_ top: Double, _ bottom: Double) -> R.Ends { R.ends(storyTop: top, storyBottom: bottom, top: 300, bottom: 800) }
        XCTAssertEqual(ends(300, 2000), R.Ends(top: true, bottom: false))
        XCTAssertEqual(ends(100, 1800), R.Ends(top: false, bottom: false))
        XCTAssertEqual(ends(-900, 800), R.Ends(top: false, bottom: true))
        XCTAssertEqual(ends(300, 600), R.Ends(top: true, bottom: true))
        XCTAssertEqual(ends(340, 2040), R.Ends(top: true, bottom: false))       // pulled down past its top
    }

    func testOnlyMovingTheStoryLeavesItsEnd() {
        func stays(_ was: Bool, _ reached: Bool, _ top: Double, _ rest: Double?) -> Bool {
            R.staysAtBottom(was: was, reached: reached, storyTop: top, rest: rest)
        }
        XCTAssertTrue(stays(true, false, -900, -900))        // a new turn, or the keyboard: the reader didn't move
        XCTAssertFalse(stays(true, false, -860, -900))       // scrolled back
        XCTAssertTrue(stays(false, true, -900, nil))         // reached again
        XCTAssertFalse(stays(false, false, -900, -900))      // reading back: a new turn changes nothing
        XCTAssertFalse(stays(true, false, 300, nil))         // a long story just opened at its top
    }

    func testARowOnTheLineKeepsWhatItSaid() {
        XCTAssertEqual(R.side(rowTop: 300, line: 300), .near)
        XCTAssertEqual(R.side(rowTop: 287, line: 300), .passed)
        XCTAssertEqual(R.side(rowTop: 313, line: 300), .below)
        XCTAssertEqual(R.report(.near, row: 2, in: [2: .passed])[2], .passed)
        XCTAssertEqual(R.report(.near, row: 2, in: [2: .below])[2], .below)
        XCTAssertEqual(R.report(.near, row: 2, in: [:])[2], .below)
        XCTAssertEqual(R.report(.passed, row: 2, in: [2: .below])[2], .passed)
    }

    func testTheNearestEarlierPictureStandsIn() {
        XCTAssertEqual(R.pictureTurn(for: sections[2], in: sections, pictured: [0, 2].contains), 2)
        XCTAssertEqual(R.pictureTurn(for: sections[2], in: sections, pictured: [0].contains), 0)
        XCTAssertNil(R.pictureTurn(for: sections[0], in: sections, pictured: [1, 2].contains))     // never one from later on
        XCTAssertNil(R.pictureTurn(for: nil, in: sections, pictured: [0].contains))
    }

    func testAnUndoneTurnsPictureGoesWithIt() {
        let before = Array(sections.dropLast())
        XCTAssertEqual(R.pictureTurn(for: R.current(before, reports: [4: .passed], atTop: false, atBottom: false), in: before, pictured: [0, 2].contains), 0)
        XCTAssertNil(R.pictureTurn(for: sections[2], in: before, pictured: [0, 2].contains))
    }

    func testVoiceOverHearsTheTurnsFirstSentence() {
        XCTAssertEqual(R.caption("## The Gate\n\nRain falls."), "The Gate")
        XCTAssertEqual(R.caption("\n**Rain** falls on the _gate_. Nobody comes."), "Rain falls on the gate.")
        XCTAssertEqual(R.caption("...\r\nWho's there? Mira turns."), "Who's there?")
        XCTAssertEqual(R.caption(""), "")
    }

    /// The same chapter gives a joined phone the same sections and the same picture as the phone running the story,
    /// though its pictures go by entry and not by turn number.
    @MainActor
    func testAJoinedPhoneShowsTheSamePicture() {
        let entries: [GameSession.Entry] = [
            .init(id: 0, role: .dm, text: "A river.", parsed: TurnParser.parse("A river."), dmTurn: 0),
            .init(id: 1, role: .player, text: "Kit: I test the rope."),
            .init(id: 2, role: .dm, text: "The rope holds.", parsed: TurnParser.parse("The rope holds."), dmTurn: 1),
            .init(id: 3, role: .player, text: "Mira: I cross."),
            .init(id: 4, role: .dm, text: "The far bank.", parsed: TurnParser.parse("The far bank."), dmTurn: 2),
        ]
        let host = R.sections(GameSession.stageRows(entries))
        let joined = R.sections(R.rows(GameSession.tableEntries(entries, latest: 4, keys: [], speakers: [:], story: UUID())))
        XCTAssertEqual(joined.map(\.rows), host.map(\.rows))
        XCTAssertEqual(joined.map(\.id), host.map(\.id))
        // Only turn 1 (entry 2) has a picture: before it there is none, from it on it stays.
        let onHost = host.map { R.pictureTurn(for: $0, in: host) { $0 == 1 } }
        let onJoined = joined.map { R.pictureTurn(for: $0, in: joined) { $0 == 2 } }
        XCTAssertEqual(onHost, [nil, 1, 1])
        XCTAssertEqual(onJoined, [nil, 2, 2])
    }

    func testHeights() {
        XCTAssertEqual(R.height(.full, width: 440, screen: 956, bars: 106), 343.2, accuracy: 0.01)
        XCTAssertEqual(R.height(.full, width: 375, screen: 667, bars: 64), 240.12, accuracy: 0.01)
        XCTAssertEqual(R.height(.compact, width: 440, screen: 956, bars: 106), 162)
        XCTAssertEqual(R.height(.none, width: 440, screen: 956, bars: 106), 0)
    }

    func testTypingShrinksTheStageButNotWhereTheTextStarts() {
        let resting = R.restingMode(wanted: true, small: false, accessibilityText: false, gathering: false)
        XCTAssertEqual(resting, .full)
        XCTAssertEqual(R.mode(resting: resting, typing: true), .compact)
        XCTAssertEqual(R.mode(resting: .none, typing: true), .none)
    }

    func testWhenTheStageIsSmallOrGone() {
        XCTAssertEqual(R.restingMode(wanted: true, small: true, accessibilityText: false, gathering: false), .compact)
        XCTAssertEqual(R.restingMode(wanted: true, small: false, accessibilityText: true, gathering: false), .compact)
        XCTAssertEqual(R.restingMode(wanted: true, small: false, accessibilityText: false, gathering: true), .compact)
        XCTAssertEqual(R.restingMode(wanted: false, small: false, accessibilityText: false, gathering: false), .none)
    }
}
