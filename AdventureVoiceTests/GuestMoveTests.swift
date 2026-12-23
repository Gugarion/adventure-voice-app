import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Every move a joined player makes reaches the host as something to do, at a live table with a Party choice
/// open, and a move that waits for the DM never holds up the rest. Names are made up.
final class GuestMoveTests: XCTestCase {
    private func liveTable() -> (Party, UUID) {
        var p = Party()
        p.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = p.players[1].id
        p.choice = PartyChoice.start(turn: 3, options: [TurnOption(letter: "A", text: "Run"), TurnOption(letter: "B", text: "Hide")],
                                     voters: p.players.map(\.id), limitMinutes: nil, hidden: false)
        p.tableMood = true
        p.yourCall = true
        p.styleVote = SkipVote(voters: p.players.map(\.id))
        p.interviews[ana.uuidString] = Interview()
        return (p, ana)
    }

    func testEveryGuestMoveDoesSomethingOnTheHost() {
        let (party, ana) = liveTable()
        let jpeg = Data(repeating: 1, count: 1000)
        let moves: [TableMove] = [
            .say("I run"), .secret("I pocket the key"), .react("I go along"), .skip, .skipVote(true), .readInbox,
            .ask(question: "Who is Brann?", term: nil), .present(true),
            .limits(dials: [:], hardLines: "", autopilot: "stays close"), .objectUndo, .agreeUndo,
            .characterPhoto(jpeg), .characterLook("a scar now", changed: true),
            .choice(.vote("A")), .choice(.add("Climb")), .choice(.react(option: "B", emoji: "😂")),
            .choice(.stance(.along)), .choice(.meanwhile("I search the hold")), .choice(.writing(true)),
            .retouch(entry: 3, fix: "She'd never run", outcome: false), .arc(ArcCard()), .confess("I'm scared"),
            .interview("A smuggler"), .mood("🔥"), .proposeStyle("party"), .styleVote(true), .face(FaceRecipe()), .reactOption(turn: 3, letter: "A", emoji: "😂"),
            .faceSource(ofPlayer: true, about: "short brown hair, glasses"),
            .takeBack, .wantPicture(3), .pronounce("SHAY-la"),
        ]
        for m in moves {
            let a = TableMoveRules.action(for: m, player: ana, live: true, party: party)
            XCTAssertNotEqual(a, .none, "\(m) was dropped")
        }
    }

    func testPartyChoiceMovesReachTheChoiceWhoeverTurnItIs() {
        let (table, ana) = liveTable()
        var party = table
        party.activeID = party.players[0].id              // the host's turn
        for a in [ChoiceAction.vote("B"), .add("Climb"), .react(option: "A", emoji: "😂")] {
            XCTAssertEqual(TableMoveRules.action(for: .choice(a), player: ana, live: true, party: party), .choice(ana, a))
            var c = party.choice!
            XCTAssertTrue(c.apply(a, by: ana), "\(a) wasn't applied")
        }
    }

    func testWordsForAVoteThatClosedGoBackToTheirPlayer() {
        let (table, ana) = liveTable()
        var party = table
        party.choice = nil
        XCTAssertEqual(TableMoveRules.action(for: .choice(.add(" Climb ")), player: ana, live: true, party: party), .late(ana, "Climb"))
        XCTAssertEqual(TableMoveRules.action(for: .choice(.meanwhile("I search")), player: ana, live: true, party: party), .late(ana, "I search"))
        XCTAssertEqual(TableMoveRules.action(for: .choice(.vote("A")), player: ana, live: true, party: party), .none)
    }

    func testOnlyMovesToTheDMWait() {
        XCTAssertTrue(TableMoveRules.waitsForDM(.say("I run")))
        XCTAssertTrue(TableMoveRules.waitsForDM(.secret("x")))
        for m: TableMove in [.choice(.vote("A")), .choice(.react(option: "A", emoji: "😂")), .mood("🔥"), .present(true), .skipVote(true), .confess("x")] {
            XCTAssertFalse(TableMoveRules.waitsForDM(m), "\(m) would wait behind the DM")
        }
    }

    func testMoveTimesAreToTheMillisecond() {
        XCTAssertEqual(CloudRules.moveTime("abc_DEF-123.ghi-1733283478123.json"), 1_733_283_478.123)
        XCTAssertNotEqual(CloudRules.moveTime("p-1733283478123.json"), CloudRules.moveTime("p-1733283478900.json"))
        XCTAssertNil(CloudRules.moveTime("p-notanumber.json"))
    }
}
