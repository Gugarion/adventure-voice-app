import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The table's event log, and who an undo asks first.
final class TableLogTests: XCTestCase {
    let sam = UUID(), ana = UUID(), host = UUID()

    func event(_ chapter: Int, _ turn: Int, _ kind: TableEvent.Kind = .move) -> TableEvent {
        TableEvent(chapter: chapter, turn: turn, kind: kind, player: sam, text: "x")
    }

    func testSteppingBackDropsWhatCameAfter() {
        let log = [event(1, 4), event(1, 6), event(1, 8), event(2, 0)]
        XCTAssertEqual(TableLog.steppedBack(log, chapter: 1, turn: 6).map(\.turn), [4])
        XCTAssertEqual(TableLog.steppedBack(log, chapter: 2, turn: 0).count, 3)       // back to the start of chapter 2
    }

    func testTheLogKeepsTheNewest() {
        var log: [TableEvent] = []
        for i in 0..<(TableLog.kept + 5) { log = TableLog.appending(event(1, i), to: log) }
        XCTAssertEqual(log.count, TableLog.kept)
        XCTAssertEqual(log.first?.turn, 5)
    }

    func testAMoveKnowsWhichOptionItPicked() {
        let options = [TurnOption(letter: "A", text: "Run"), TurnOption(letter: "B", text: "Hide"), TurnOption(letter: "C", text: "Fight")]
        XCTAssertEqual(TableLog.optionLetter("B) Hide", options: options), "B")
        XCTAssertEqual(TableLog.optionLetter("c", options: options), "C")
        XCTAssertNil(TableLog.optionLetter("Ask the guard about the key", options: options))
        XCTAssertNil(TableLog.optionLetter("B) Hide", options: []))
        XCTAssertEqual(TableLog.optionsText(options), "A) Run\nB) Hide\nC) Fight")
    }

    func testUndoAsksOnlyPlayersOnTheirOwnPhones() {
        let couch = UUID()                                  // plays on the host's phone
        let turns = [[host], [sam, couch], [ana], [sam]]
        XCTAssertEqual(RewindRules.playersToAsk(turns, host: host, onOwnPhone: [sam, ana]), [sam, ana])
        XCTAssertEqual(RewindRules.playersToAsk([[host], [couch]], host: host, onOwnPhone: [sam]), [])
    }

    func testUndoGoesAheadOnceEveryoneAgrees() {
        var p = UndoProposal(pointID: UUID(), label: "before x", asking: [sam, ana])
        XCTAssertEqual(p.waitingOn, [sam, ana])
        p.agreed = [ana]
        XCTAssertEqual(p.waitingOn, [sam])
        p.agreed.append(sam)
        XCTAssertTrue(p.waitingOn.isEmpty)
    }

    func testTheReasonReachesTheDM() {
        let note = RewindRules.reasonNote("Mira would never run", label: "\u{201C}Run\u{201D}", redo: false)
        XCTAssertTrue(note.contains("stepped the story back to before \u{201C}Run\u{201D}, because: Mira would never run"))
        XCTAssertTrue(RewindRules.reasonNote("too long", label: "x", redo: true).contains("asked for a new reply to x"))
    }
}
