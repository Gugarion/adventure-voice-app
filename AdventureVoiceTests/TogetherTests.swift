import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Together moments: reconciliation, the story clock and hidden-until-reveal readiness. Names are made up.
final class TogetherTests: XCTestCase {
    func testReconciliationTurn() {
        let t = TurnParser.parse("""
        You both reach the idol at once.
        [[reconcile: mara, theo]] Mara and Theo both grab the idol.
        [[options: mara]]
        A) Pull hard
        B) Let go and trip him
        [[options: theo]]
        A) Hold on
        B) Shove her away
        [[clock: the floor gives way in two minutes]]
        [[scene: two explorers grabbing an idol | cast: mara, theo | place: temple]]
        """)
        XCTAssertEqual(t.reconcile?.keys, ["mara", "theo"])
        XCTAssertEqual(t.reconcile?.text, "Mara and Theo both grab the idol.")
        XCTAssertTrue(t.body.contains("Mara and Theo both grab the idol."), "the clash is part of the story")
        XCTAssertEqual(t.playerOptions.map(\.key), ["mara", "theo"])
        XCTAssertEqual(t.clock, "the floor gives way in two minutes")
        XCTAssertFalse(t.body.contains("[["))
    }

    func testMarkers() {
        XCTAssertNil(TogetherRules.reconcileMarker("[[reconcile: ]] x"))
        XCTAssertNil(TogetherRules.clockMarker("[[clock: ]]"))
        XCTAssertEqual(TogetherRules.clockMarker("[[Clock: 3 minutes]]"), "3 minutes")
    }

    func testReconcileMessage() {
        let m = TogetherRules.reconcileMessage([(label: "Ana (Mara)", move: "Pull hard"), (label: "Bo (Theo)", move: "Hold on")], clash: "both grab the idol")
        XCTAssertTrue(m.hasPrefix("Reconciliation (both grab the idol):\nAna (Mara): Pull hard\nBo (Theo): Hold on"))
    }

    func testReadinessHidesTheMoves() {
        var party = Party()
        party.players = [PartyPlayer(name: "Ana"), PartyPlayer(name: "Bo"), PartyPlayer(name: "Cy")]
        party.players[2].present = false
        let r = TogetherRules.readiness(party, declared: [party.players[0].id])
        XCTAssertEqual(r.ready, ["Ana"])
        XCTAssertEqual(r.deciding, ["Bo"])
    }
}
