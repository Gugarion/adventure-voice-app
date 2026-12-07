import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Your call (check-ins and Retouch) and arc cards. Names are made up.
final class YourCallTests: XCTestCase {
    func testCheckInIsParsedApartFromTheStory() {
        let turn = TurnParser.parse("""
        Arrows rain down on the ridge. {mara|tense} "Down!"
        [[your call: mara]] Mara is about to dive behind the wall.
        A) Dive into the trench instead
        B) Hold her ground
        [[scene: arrows over a ridge | cast: mara | place: ridge]]
        """)
        XCTAssertEqual(turn.yourCall?.key, "mara")
        XCTAssertEqual(turn.yourCall?.text, "Mara is about to dive behind the wall.")
        XCTAssertEqual(turn.yourCall?.alternatives.map(\.letter), ["A", "B"])
        XCTAssertTrue(turn.options.isEmpty, "the alternatives aren't the turn's options")
        XCTAssertFalse(turn.body.contains("about to dive"))
        XCTAssertNotNil(turn.scene)
        XCTAssertNil(TurnParser.parse("A) Go\nB) Stay\nC) Wait").yourCall)
    }

    func testMarker() {
        XCTAssertEqual(YourCallRules.marker("[[Your Call: Mara]] She's about to run.")?.key, "mara")
        XCTAssertNil(YourCallRules.marker("[[options: mara]]"))
        XCTAssertNil(YourCallRules.marker("[[your call: ]] x"))
    }

    func testAnswers() {
        let check = YourCallCheck(key: "mara", text: "Mara is about to dive.",
                                  alternatives: [TurnOption(letter: "A", text: "Dive into the trench"), TurnOption(letter: "B", text: "Hold her ground")])
        XCTAssertEqual(YourCallRules.answer("OK", by: "Ana (Mara)", check: check), "[[your call]] Ana (Mara): OK, go ahead with it.")
        XCTAssertEqual(YourCallRules.answer("go ahead!", by: "Mara", check: check), "[[your call]] Mara: OK, go ahead with it.")
        XCTAssertEqual(YourCallRules.answer("B) Hold her ground", by: "Mara", check: check), "[[your call]] Mara changes it: Hold her ground")
        XCTAssertEqual(YourCallRules.answer("She climbs the tree", by: "Mara", check: check), "[[your call]] Mara changes it: She climbs the tree")
        XCTAssertEqual(YourCallRules.publicView("[[your call]] Mara changes it: She climbs"), "Mara changes it: She climbs")
    }

    func testOutcomeOnlyOnTheLatestTurnBeforeAnyoneActs() {
        XCTAssertTrue(YourCallRules.canChangeOutcome(entry: 5, latestDM: 5, lastEntry: 5, votesIn: false))
        XCTAssertFalse(YourCallRules.canChangeOutcome(entry: 3, latestDM: 5, lastEntry: 5, votesIn: false))
        XCTAssertFalse(YourCallRules.canChangeOutcome(entry: 5, latestDM: 5, lastEntry: 6, votesIn: false), "someone acted since")
        XCTAssertFalse(YourCallRules.canChangeOutcome(entry: 5, latestDM: 5, lastEntry: 5, votesIn: true), "votes are in")
    }

    func testArcCardsForTheDM() {
        var party = Party()
        party.players = [PartyPlayer(name: "Ana", character: "Mara"), PartyPlayer(name: "Bo", character: "Theo"), PartyPlayer(name: "Cy")]
        var card = ArcCard(want: "find her brother", flaw: "pride", line: "never kills")
        card.bonds[party.players[1].id.uuidString] = "owes him her life"
        XCTAssertFalse(card.isEmpty)
        XCTAssertTrue(ArcCard().isEmpty)
        party.players[0].arc = card
        party.players[1].arcOffered = true
        let lines = party.arcLines()
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0], "Arc card for Mara (only Ana changes it): want: find her brother; flaw or fear: pride; line: never kills; bonds: with Theo: owes him her life.")
        XCTAssertEqual(lines[1], "Bo skipped Theo's arc card for now.")
        XCTAssertTrue(party.header(speaker: nil).contains("Arc card for Mara"))
        XCTAssertFalse(party.header(speaker: nil).contains("Your call is off"))
        party.yourCall = false
        XCTAssertTrue(party.header(speaker: nil).contains("Your call is off"))
    }

    func testUndoKeepsTheCardsAndTheSetting() {
        var saved = Party()
        saved.players = [PartyPlayer(name: "Ana", character: "Mara")]
        var now = saved
        now.players[0].arc = ArcCard(want: "home")
        now.players[0].arcOffered = true
        now.yourCall = false
        let back = RewindRules.mergeParty(current: now, saved: saved)
        XCTAssertEqual(back.players[0].arc?.want, "home")
        XCTAssertTrue(back.players[0].arcOffered)
        XCTAssertFalse(back.yourCall)
    }

    func testRetouchFromAnotherPhone() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .retouch(entry: 4, fix: "  colder ", outcome: false), player: ana, live: true, party: party),
                       .retouch(ana, entry: 4, fix: "colder", outcome: false))
        XCTAssertEqual(TableMoveRules.action(for: .retouch(entry: 4, fix: " ", outcome: false), player: ana, live: true, party: party), .none)
        party.yourCall = false
        XCTAssertEqual(TableMoveRules.action(for: .retouch(entry: 4, fix: "colder", outcome: true), player: ana, live: true, party: party), .none)
        XCTAssertEqual(TableMoveRules.action(for: .arc(nil), player: ana, live: false, party: party), .arc(ana, nil))
    }

    func testOldPartiesLoadWithYourCallOn() throws {
        let data = Data(#"{"players":[{"name":"Ana"}]}"#.utf8)
        let p = try JSONDecoder().decode(Party.self, from: data)
        XCTAssertTrue(p.yourCall)
        XCTAssertNil(p.players[0].arc)
        XCTAssertFalse(p.players[0].arcOffered)
    }
}
