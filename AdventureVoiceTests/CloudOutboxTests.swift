import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A joined phone's moves over iCloud are never lost when a write fails, its own vote or option stays shown
/// while it travels, and "writing" dots don't stay up for good.
final class CloudOutboxTests: XCTestCase {
    let me = UUID(), other = UUID()
    let options = [TurnOption(letter: "A", text: "Hide"), TurnOption(letter: "B", text: "Run"), TurnOption(letter: "C", text: "Fight")]

    func round() -> PartyChoice {
        PartyChoice.start(turn: 2, options: options, voters: [me, other], limitMinutes: nil, hidden: false)
    }

    func testMovesWaitUntilICloudHasThemInOrder() {
        var box = CloudOutbox()
        box.add(path: "s/moves/p-1.json", move: Data([1]), choice: .writing(true))
        box.add(path: "s/moves/p-2.json", move: Data([2]), choice: .add("Climb the mast"))
        box.add(path: "s/moves/p-3.json", move: Data([3]), choice: nil)
        XCTAssertEqual(box.unwritten.map(\.path), ["s/moves/p-1.json", "s/moves/p-2.json", "s/moves/p-3.json"])
        box.markWritten("s/moves/p-1.json", at: Date())
        XCTAssertEqual(box.unwritten.map(\.path), ["s/moves/p-2.json", "s/moves/p-3.json"])
    }

    func testAWrittenMoveIsForgottenOnceTheHostHasHadTimeToTakeIt() {
        var box = CloudOutbox()
        let t = Date(timeIntervalSince1970: 1_000_000)
        box.add(path: "a", move: Data(), choice: .add("Climb the mast"))
        box.add(path: "b", move: Data(), choice: nil)
        box.add(path: "c", move: Data(), choice: .vote("B"))
        box.markWritten("a", at: t)
        box.markWritten("b", at: t)
        XCTAssertEqual(box.items.map(\.path), ["a", "c"])                   // a plain move (a photo, a secret) goes once written
        XCTAssertFalse(box.forget(hostUpdated: t.addingTimeInterval(10)))   // the host may not have it yet
        box.forget(hostUpdated: t.addingTimeInterval(CloudOutbox.hostCatchUp + 1))
        XCTAssertEqual(box.items.map(\.path), ["c"])                        // never written: kept
    }

    func testASavedOutboxComesBackAndWhatCantGoOutIsToldNotKept() throws {
        var box = CloudOutbox()
        box.add(path: "s/moves/new-id-1.json", move: Data([1]), choice: nil)
        let same = CloudOutbox.load(try JSONEncoder().encode(box), phone: "new-id")
        XCTAssertEqual(same.box.items.map(\.move), [Data([1])])
        XCTAssertFalse(same.lost)
        // Nothing saved: nothing lost.
        XCTAssertFalse(CloudOutbox.load(nil, phone: "new-id").lost)
        // Named for the id this phone had before: the host would take it for a forgery.
        box.add(path: "s/moves/old-id-2.json", move: Data([2]), choice: nil)
        let moved = CloudOutbox.load(try JSONEncoder().encode(box), phone: "new-id")
        XCTAssertEqual(moved.box.items.map(\.path), ["s/moves/new-id-1.json"])
        XCTAssertTrue(moved.lost)
        // Saved by a build that kept readable signed moves.
        let old = CloudOutbox.load(Data(#"{"items":[{"path":"s/moves/new-id-1.json","data":"AQ==","created":0}]}"#.utf8), phone: "new-id")
        XCTAssertTrue(old.box.items.isEmpty)
        XCTAssertTrue(old.lost)
    }

    func testMyOptionAndVoteStayShownWhileTheyTravel() {
        var box = CloudOutbox()
        box.add(path: "1", move: Data(), choice: .writing(true))
        box.add(path: "2", move: Data(), choice: .add("Climb the mast"))
        box.add(path: "3", move: Data(), choice: .vote("A"))
        var host = round()
        host.apply(.writing(true), by: me)                     // the host only heard the first
        let shown = box.overlay(host, by: me)
        XCTAssertEqual(shown.added(by: me)?.text, "Climb the mast")
        XCTAssertFalse(shown.writing.contains(me))             // the option ends the writing
        XCTAssertEqual(shown.votes[me.uuidString], "A")
        XCTAssertEqual(box.overlay(shown, by: me), shown)      // once the host has them, nothing changes
    }

    func testOldVotesArentSentLateButOtherMovesAre() {
        var box = CloudOutbox()
        box.add(path: "vote", move: Data(), choice: .vote("A"))
        box.add(path: "move", move: Data(), choice: nil)
        box.dropOldChoices(now: Date().addingTimeInterval(CloudOutbox.choiceTooOld + 5))
        XCTAssertEqual(box.items.map(\.path), ["move"])
    }

    func testFailedWritesAreTriedAgainSoonThenEveryMinute() {
        XCTAssertEqual(CloudOutbox.retryDelay(attempt: 0), 2)
        XCTAssertEqual(CloudOutbox.retryDelay(attempt: 3), 20)
        XCTAssertEqual(CloudOutbox.retryDelay(attempt: 50), 60)
    }

    func testWritingDotsGoWhenAPhoneGoesQuiet() {
        let opened = Date(timeIntervalSince1970: 1_000_000)
        let now = opened.addingTimeInterval(TypingRules.staleAfter + 60)
        let heard = [me: now.addingTimeInterval(-TypingRules.renewEvery)]
        // I said "still writing" a minute ago; the other phone was last heard of when the app opened.
        XCTAssertEqual(TypingRules.stale(writing: [me, other], lastHeard: heard, since: opened, now: now), [other])
        XCTAssertEqual(TypingRules.stale(writing: [other], lastHeard: [:], since: opened, now: opened.addingTimeInterval(60)), [])
        XCTAssertLessThan(TypingRules.renewEvery * 2, TypingRules.staleAfter)
    }
}
