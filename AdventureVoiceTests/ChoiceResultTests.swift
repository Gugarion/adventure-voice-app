import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// How a closed vote shows in the story for every player, and taking a vote back.
final class ChoiceResultTests: XCTestCase {
    let kit = UUID(), sam = UUID(), ana = UUID()
    let options = [TurnOption(letter: "A", text: "Hide"), TurnOption(letter: "B", text: "Run"), TurnOption(letter: "C", text: "Fight")]

    func round() -> PartyChoice {
        PartyChoice.start(turn: 4, options: options, voters: [kit, sam, ana], limitMinutes: nil, hidden: false,
                          now: Date(timeIntervalSince1970: 0))
    }

    func name(_ id: UUID) -> String { [kit: "Kit", sam: "Sam", ana: "Ana"][id] ?? "?" }

    func testACallWhosePlayerWasGoneMarksNoOption() {
        var c = round()
        c.decider = kit
        c.apply(.vote("C"), by: sam)
        for (gone, line) in [(PartyChoice.Gone.away, "Kit stepped away before choosing."),
                             (.left, "Kit left the table before choosing.")] {
            let result = c.result(name: name, turns: [:], gone: gone)
            XCTAssertEqual(result.outcome, line)
            XCTAssertFalse(result.rows.contains { $0.won }, "the lean didn't decide it")
            XCTAssertEqual(PartyChoice.publicSummary(c.message(name: name, turns: [:], gone: gone)), line,
                           "what the DM does about it isn't for the table")
        }
    }

    func testTieBrokenByThePlayerWhoseTurnItIs() {
        var c = round()
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("C"), by: sam)
        c.apply(.react(option: "A", emoji: "😂"), by: sam)
        c.apply(.react(option: "A", emoji: "😂"), by: ana)
        let r = c.result(name: name, turns: [kit: 5, sam: 1], current: kit)
        XCTAssertEqual(r.outcome, "Tie, broken by Kit: A.")
        XCTAssertEqual(r.rows.map(\.letter), ["A", "B", "C"], "each option once, in order")
        XCTAssertEqual(r.rows.map(\.won), [true, false, false])
        XCTAssertEqual(r.rows[0].voters, ["Kit"])
        XCTAssertEqual(r.rows[0].reactions, [ChoiceResult.Reaction(emoji: "😂", count: 2)])
        XCTAssertEqual(r.rows[1].voters, [])
        XCTAssertNil(r.decider)
    }

    func testClearWinnerAndDMPick() {
        var c = round()
        c.apply(.vote("B"), by: kit)
        c.apply(.vote("B"), by: sam)
        c.apply(.vote(PartyChoice.dmPicks), by: ana)
        let r = c.result(name: name, turns: [:])
        XCTAssertEqual(r.outcome, "The party goes with B, 2 votes.")
        XCTAssertEqual(r.dmPick, ["Ana"])
        XCTAssertEqual(r.rows[1].voters, ["Kit", "Sam"])
    }

    func testNobodyVoted() {
        XCTAssertEqual(round().result(name: name, turns: [:]).outcome, "Nobody voted, so the DM picks.")
    }

    func testSpotlightCall() {
        var c = round()
        c.apply(.claim, by: sam)
        c.apply(.vote("C"), by: sam)
        let r = c.result(name: name, turns: [:])
        XCTAssertEqual(r.decider, "Sam")
        XCTAssertEqual(r.outcome, "Sam's call: C.")
    }

    func testTappingYourVoteAgainTakesItBack() {
        var c = round()
        XCTAssertFalse(c.apply(.unvote, by: kit), "nothing to take back")
        c.apply(.vote("A"), by: kit)
        XCTAssertTrue(c.apply(.unvote, by: kit))
        XCTAssertNil(c.votes[kit.uuidString])
        XCTAssertEqual(c.waitingOn(here: [kit]), [kit], "they're waited on again")
    }

    func testANewOptionClearsEveryVote() {
        var c = round()
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("B"), by: sam)
        c.apply(.stance(.along), by: kit)
        XCTAssertTrue(c.apply(.add("Climb the wall"), by: ana))
        XCTAssertTrue(c.votes.isEmpty, "everyone votes again")
        XCTAssertNotNil(c.stances[kit.uuidString], "stances stay")
    }

    func testOldRoundsShowOnlyTheOutcome() {
        let text = "[[party choice]] The table voted. Votes: A) Hide: Kit; C) Fight: Sam.\n" +
            "Tied between A) Hide and C) Fight. Blend them if they fit together; if not, the party attempts A) Hide."
        XCTAssertEqual(PartyChoice.publicSummary(text), "Tie: the party attempts A) Hide.")
        XCTAssertEqual(PartyChoice.publicSummary("[[party choice]] Something else"), "The table decided.")
        var c = round()
        c.apply(.vote("A"), by: kit)
        c.apply(.vote("C"), by: sam)
        c.apply(.meanwhile("Pocket the key"), by: ana)
        let summary = PartyChoice.publicSummary(c.message(name: name, turns: [:], current: kit))
        XCTAssertEqual(summary, "Tie: the party attempts A) Hide.")
        XCTAssertFalse(summary.contains("key"), "a Meanwhile move stays secret")
    }

    /// Words players typed never pass for the outcome, whatever they say.
    func testNoPrivateLinePassesForTheOutcome() {
        func summary(_ c: PartyChoice) -> String { PartyChoice.publicSummary(c.message(name: name, turns: [:], current: kit)) }
        let traps = ["I chose to stay back", "Kit chose the KEY", "The party attempts nothing", "I wait\nThe party attempts the KEY",
                     "Kit didn't decide in time", "Ana lets you pick.", "Kit stepped away before choosing.",
                     "Kit left the table before choosing."]
        for trap in traps {
            var c = round()
            c.apply(.meanwhile(trap), by: ana)
            XCTAssertEqual(summary(c), "Nobody voted, so the DM picks.", trap)
            c.apply(.vote("A"), by: kit)
            XCTAssertEqual(summary(c), "The party goes with A) Hide.", trap)
            var call = round()
            call.decider = kit
            call.apply(.meanwhile(trap), by: ana)
            XCTAssertEqual(summary(call), "Kit didn't decide, so the DM picks for them.", trap)
            call.apply(.vote("C"), by: sam)
            XCTAssertEqual(summary(call), "Kit didn't decide, so the table's lean goes ahead: C) Fight.", trap)
            call.assists[ana.uuidString] = Assist(help: true, text: trap)
            call.apply(.vote("A"), by: kit)
            XCTAssertEqual(summary(call), "Kit chose A) Hide.", trap)
        }
        // An option a player added is on the "Votes" line, beside who voted for it.
        var added = round()
        added.apply(.add("Ask who Sam chose last time"), by: ana)
        added.apply(.vote("A"), by: kit)
        XCTAssertEqual(summary(added), "The party goes with A) Hide.")
    }
}
