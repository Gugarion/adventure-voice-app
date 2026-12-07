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
        box.add(path: "s/moves/p-1.json", data: Data([1]), choice: .writing(true))
        box.add(path: "s/moves/p-2.json", data: Data([2]), choice: .add("Climb the mast"))
        box.add(path: "s/moves/p-3.json", data: Data([3]), choice: nil)
        XCTAssertEqual(box.unwritten.map(\.path), ["s/moves/p-1.json", "s/moves/p-2.json", "s/moves/p-3.json"])
        box.markWritten("s/moves/p-1.json", at: Date())
        XCTAssertEqual(box.unwritten.map(\.path), ["s/moves/p-2.json", "s/moves/p-3.json"])
    }

    func testAWrittenMoveIsForgottenOnceTheHostHasHadTimeToTakeIt() {
        var box = CloudOutbox()
        let t = Date(timeIntervalSince1970: 1_000_000)
        box.add(path: "a", data: Data(), choice: .add("Climb the mast"))
        box.add(path: "b", data: Data(), choice: nil)
        box.add(path: "c", data: Data(), choice: .vote("B"))
        box.markWritten("a", at: t)
        box.markWritten("b", at: t)
        XCTAssertTrue(box.forget(hostUpdated: t.addingTimeInterval(5)))     // a plain move goes once written
        XCTAssertEqual(box.items.map(\.path), ["a", "c"])
        XCTAssertFalse(box.forget(hostUpdated: t.addingTimeInterval(10)))   // the host may not have it yet
        box.forget(hostUpdated: t.addingTimeInterval(CloudOutbox.hostCatchUp + 1))
        XCTAssertEqual(box.items.map(\.path), ["c"])                        // never written: kept
    }

    func testMyOptionAndVoteStayShownWhileTheyTravel() {
        var box = CloudOutbox()
        box.add(path: "1", data: Data(), choice: .writing(true))
        box.add(path: "2", data: Data(), choice: .add("Climb the mast"))
        box.add(path: "3", data: Data(), choice: .vote("A"))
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
        box.add(path: "vote", data: Data(), choice: .vote("A"))
        box.add(path: "move", data: Data(), choice: nil)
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
