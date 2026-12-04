import XCTest

/// The same move rules for nearby and iCloud players. Names are made up.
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

    func testAnyPlayerCanHaveOneOfTheirFacesPaintedAgain() {
        let party = table(), ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .redoFace(FaceExpression.smirking.emoji), player: ana, live: true, party: party),
                       .redoFace(ana, .smirking))
        XCTAssertEqual(TableMoveRules.action(for: .redoFace("🦖"), player: ana, live: true, party: party), TableAction.none)
    }

    func testObjectingToAnUndo() {
        let party = table(), ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .objectUndo, player: ana, live: true, party: party), .objectUndo(ana))
        XCTAssertEqual(TableMoveRules.action(for: .objectUndo, player: ana, live: false, party: party), .objectUndo(ana))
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

    func testPlanningRoundWaitsForEveryoneHere() {
        var party = table()
        party.mode = .plan
        party.players[2].present = false                 // Bo is away, so nobody waits for him
        let host = party.players[0].id, ana = party.players[1].id
        XCTAssertFalse(TableMoveRules.roundReady(party, declared: []))
        XCTAssertEqual(TableMoveRules.waitingFor(party, declared: [host]).map(\.name), ["Ana"])
        XCTAssertFalse(TableMoveRules.roundReady(party, declared: [host]))
        XCTAssertTrue(TableMoveRules.roundReady(party, declared: [host, ana]))
        XCTAssertTrue(Party.Mode.plan.collectsMoves && Party.Mode.encounter.collectsMoves)
        XCTAssertFalse(Party.Mode.narrative.collectsMoves || Party.Mode.spotlight.collectsMoves)
    }

    func testRoundMessages() {
        var party = table()
        let host = party.players[0].id
        party.mode = .encounter
        let fight = TableMoveRules.roundMessage(party, moves: [host: "I duck"])
        XCTAssertTrue(fight.hasPrefix("Moves this round:\nHost: I duck"))
        XCTAssertTrue(fight.contains("Ana, Bo held back"))

        party.mode = .plan
        party.planSpan = "the next ten minutes"
        let plan = TableMoveRules.roundMessage(party, moves: [host: "I pick the lock"])
        XCTAssertTrue(plan.hasPrefix("Plans for the next ten minutes:\nHost: I pick the lock"))
        XCTAssertTrue(plan.contains("Ana, Bo didn't give a plan in time"))
        XCTAssertTrue(plan.contains("Move the clock no further"))
    }
}
