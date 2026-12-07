import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The chime, tap and glow when the table waits on this phone's players: only for something new, never again.
final class WaitingCueTests: XCTestCase {
    let kit = UUID(), sam = UUID()
    let options = [TurnOption(letter: "A", text: "Hide"), TurnOption(letter: "B", text: "Run")]

    func choice(decider: UUID? = nil) -> PartyChoice {
        PartyChoice.start(turn: 2, options: options, voters: [kit, sam], limitMinutes: nil, hidden: false, decider: decider)
    }

    func testAVoteYouHaventCastWaitsOnYouUntilYouVote() {
        var c = choice()
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], choice: c)), [.choice])
        c.apply(.vote("A"), by: kit)
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], choice: c)), [])
        c.apply(.add("We climb"), by: sam)
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], choice: c)), [.choice], "a new option clears your vote: vote again")
    }

    func testASpotlightWaitsOnlyOnItsPlayer() {
        let c = choice(decider: sam)
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], choice: c)), [])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [sam], choice: c)), [.choice])
    }

    func testYourTurnOnlyOnceTheDMIsDone() {
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], active: kit, turnOpen: true)), [.turn])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], active: kit, turnOpen: false)), [], "still being told")
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], active: sam, turnOpen: true)), [])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], active: kit, turnOpen: true, choice: choice())), [.choice],
                       "with a vote open, the vote is what's waiting")
    }

    func testOtherThingsThatWait() {
        let skip = SkipVote(voters: [kit, sam])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], skipVote: skip)), [.vote])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], reaction: ReactionBeat(proposal: "Go", players: [kit]))), [.reaction])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], undoWaitingOn: [kit])), [.undo])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], call: kit)), [.call])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [kit], collectsMoves: true, undeclared: [kit, sam])), [.move])
        XCTAssertEqual(WaitingCue.reasons(.init(mine: [], call: kit)), [], "a phone with nobody on it is never waited on")
    }

    func testOnlySomethingNewChimes() {
        XCTAssertTrue(WaitingCue.shouldCue(before: [], now: [.choice]))
        XCTAssertFalse(WaitingCue.shouldCue(before: [.choice], now: [.choice]), "never again for the same thing")
        XCTAssertFalse(WaitingCue.shouldCue(before: [.choice, .vote], now: [.choice]), "something ending isn't news")
        XCTAssertTrue(WaitingCue.shouldCue(before: [.choice], now: [.choice, .vote]))
    }
}
