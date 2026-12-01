import XCTest

/// The same move rules for nearby, folder and relay players. Names are made up.
final class TableMoveRulesTests: XCTestCase {
    private func table() -> Party {
        var p = Party()
        p.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana"), PartyPlayer(name: "Bo", character: "Mira")]
        return p
    }

    func testLiveAndOwnTimeMoves() {
        let party = table(), ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .say("I run"), player: ana, live: true, party: party), .act(ana, "I run"))
        XCTAssertEqual(TableMoveRules.action(for: .say("I run"), player: ana, live: false, party: party), .ownTimeMove(ana, "I run"))
        XCTAssertEqual(TableMoveRules.action(for: .secret("x"), player: ana, live: true, party: party), .secret(ana, "x"))
        XCTAssertEqual(TableMoveRules.action(for: .present(false), player: ana, live: true, party: party), .setPresent(ana, false))
        XCTAssertEqual(TableMoveRules.action(for: .present(false), player: ana, live: false, party: party), .setOwnTime(ana, false))
        XCTAssertEqual(TableMoveRules.action(for: .readInbox, player: ana, live: false, party: party), .markRead(ana))
        XCTAssertTrue(TableMoveRules.action(for: .secret("x"), player: ana, live: true, party: party).isSecret)
    }

    func testMovesWithoutASeatDoNothing() {
        XCTAssertEqual(TableMoveRules.action(for: .say("hi"), player: nil, live: true, party: table()), .none)
    }

    func testOwnTimeSkipCountsOnce() {
        var party = table()
        let ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .skip, player: ana, live: false, party: party), .ownTimeSkip(ana))
        party.ownTimeSkips = [ana.uuidString]
        XCTAssertEqual(TableMoveRules.action(for: .skip, player: ana, live: false, party: party), .none)
        XCTAssertEqual(TableMoveRules.action(for: .skip, player: ana, live: true, party: party), .requestSkip(ana))
    }

    func testSeats() {
        let party = table()
        XCTAssertTrue(TableMoveRules.canClaim(party.players[1].id, party: party, heldByAnotherPhone: false))
        XCTAssertFalse(TableMoveRules.canClaim(party.players[1].id, party: party, heldByAnotherPhone: true))
        XCTAssertFalse(TableMoveRules.canClaim(party.players[0].id, party: party, heldByAnotherPhone: false))   // the host's own seat
        XCTAssertFalse(TableMoveRules.canClaim(UUID(), party: party, heldByAnotherPhone: false))
        XCTAssertEqual(TableMoveRules.nameTaken(" ana ", in: party)?.name, "Ana")
        XCTAssertNil(TableMoveRules.nameTaken("Mira", in: party))         // a character's name isn't a player's name
        XCTAssertNil(TableMoveRules.nameTaken("An", in: party))
    }
}
