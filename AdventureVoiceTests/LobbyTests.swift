import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Starting with friends: the setup marker, private interviews and the Bonds round. Names are made up.
final class LobbyTests: XCTestCase {
    let finished = """
    Welcome aboard, Mara.
    [[character]]
    name: Mara Vell
    look: Wiry, short grey hair, a patched blue coat
    summary: A smuggler who owes everyone money.
    want: to buy back her ship
    flaw: pride
    line: never sells out a crewmate
    """

    func testCharacterBlock() {
        let d = LobbyRules.parseCharacter(finished)
        XCTAssertEqual(d?.name, "Mara Vell")
        XCTAssertEqual(d?.look, "Wiry, short grey hair, a patched blue coat")
        XCTAssertEqual(d?.arc, ArcCard(want: "to buy back her ship", flaw: "pride", line: "never sells out a crewmate"))
        XCTAssertEqual(LobbyRules.visible(finished), "Welcome aboard, Mara.")
        XCTAssertNil(LobbyRules.parseCharacter("What's your name?\nA) Mara\nB) Theo\nC) Something else"))
        XCTAssertNil(LobbyRules.parseCharacter("[[character]]\nlook: tall"), "no name, not done")
    }

    func testSetupEndsWithTheInterviewsMarker() {
        let t = TurnParser.parse("[Setup done: a heist in a floating city.]\n[[interviews]]")
        XCTAssertTrue(t.startsInterviews)
        XCTAssertFalse(t.body.contains("interviews]]"))
        XCTAssertFalse(TurnParser.parse("A) Go\nB) Stay\nC) Wait").startsInterviews)
        XCTAssertTrue(LobbyRules.setupNote(names: ["Ana", "Bo"]).contains("[[interviews]]"))
    }

    func testBondsMessage() {
        let d = LobbyRules.parseCharacter(finished)!
        let m = LobbyRules.bondsMessage(made: [(player: "Ana", draft: d)], unfinished: ["Bo"])
        XCTAssertTrue(m.hasPrefix("[[bonds]]"))
        XCTAssertTrue(m.contains("- Ana plays Mara Vell: A smuggler who owes everyone money. Look: Wiry"))
        XCTAssertTrue(m.contains("Still to finish: Bo"))
        XCTAssertTrue(LobbyRules.lateJoinerNote(d, player: "Ana").contains("write their entrance"))
    }

    func testInterviewAnswersFromOtherPhones() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .interview("A smuggler"), player: ana, live: true, party: party),
                       .interview(ana, "A smuggler"), "no interview running: the words still arrive, and their player is told")
        party.interviews[ana.uuidString] = Interview()
        XCTAssertEqual(TableMoveRules.action(for: .interview(" A smuggler "), player: ana, live: true, party: party), .interview(ana, "A smuggler"))
        XCTAssertFalse(party.interviews[ana.uuidString]!.done)
        let long = String(repeating: "a", count: TypedText.limit)
        XCTAssertEqual(TableMoveRules.action(for: .interview(long), player: ana, live: true, party: party), .interview(ana, long), "whole")
        XCTAssertTrue(TableMove.interview(long + "a").isOverLimit)
        XCTAssertFalse(TableMove.interview(long).isOverLimit)
        for move: TableMove in [.confess(long + "a"), .choice(.add(long + "a")), .choice(.meanwhile(long + "a")),
                                .choice(.assist(help: true, text: long + "a")), .pronounce(String(repeating: "a", count: 61))] {
            XCTAssertTrue(move.isOverLimit)
        }
        let passage = AskRequest.full(long, about: String(repeating: "p", count: 5000))
        XCTAssertFalse(TableMove.ask(question: passage, term: nil).isOverLimit, "a full question about a passage still goes")
    }

    func testTableRuleIdeasFitTheirBoxes() {
        for page in TableRules.notePages {
            let ideas = TableRuleHints.ideas(page)
            XCTAssertGreaterThanOrEqual(ideas.count, 3)
            let all = ideas.reduce("") { TableRuleHints.adding($1, to: $0) }
            XCTAssertLessThan(all.count, TableRules.maxNoteLength)
        }
        XCTAssertEqual(TableRuleHints.adding("No spiders.", to: " Be kind. "), "Be kind.\nNo spiders.")
    }

    func testInterviewsSurviveAStepBack() {
        var now = Party()
        now.players = [PartyPlayer(name: "Ana")]
        let saved = now
        now.interviews[now.players[0].id.uuidString] = Interview(lines: [InterviewLine(dm: true, text: "Who are you?")])
        now.interviewsStart = true
        let back = RewindRules.mergeParty(current: now, saved: saved)
        XCTAssertEqual(back.interviews.count, 1)
        XCTAssertTrue(back.interviewsStart)
    }
}
