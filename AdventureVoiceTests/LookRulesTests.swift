import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Restated looks, and redrawing pictures after a change. Looks over time live in DossierRulesTests.
final class LookRulesTests: XCTestCase {
    func testChangedSheetsKeepTheSameOne() {
        let p = LookRules.changedSheetPrompt(look: "older, grey streak", style: "Ink", character: true)
        XCTAssertTrue(p.hasPrefix("Ink."))
        XCTAssertTrue(p.contains("same person as in picture 1, now: older, grey streak"))
        XCTAssertTrue(LookRules.changedSheetPrompt(look: "refitted", style: "Ink", character: false)
            .contains("the same one as in picture 1, now: refitted"))
    }

    func testOnlyKeptPicturesThatShowItAreRedrawn() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let pics = [
            LookRules.Picture(id: a, chapter: 1, shows: true, chosen: true),
            LookRules.Picture(id: b, chapter: 1, shows: true, chosen: false),    // a version not kept
            LookRules.Picture(id: c, chapter: 3, shows: false, chosen: true),    // someone else
            LookRules.Picture(id: d, chapter: 5, shows: true, chosen: true),
        ]
        XCTAssertEqual(LookRules.redraw(pics, from: nil), [a, d])
        XCTAssertEqual(LookRules.redraw(pics, from: 4), [d])
        XCTAssertEqual(LookRules.redraw(pics, from: 6), [])
    }

    func testRedrawTimeEstimate() {
        XCTAssertEqual(LookRules.estimate(0), "")
        XCTAssertEqual(LookRules.estimate(1), "about 4 to 26 minutes")
        XCTAssertEqual(LookRules.estimate(3), "about 12 minutes to 1.3 hours")
        XCTAssertEqual(LookRules.estimate(30), "about 2 to 13 hours")
        XCTAssertEqual(LookRules.estimate(3, each: LookRules.minutesOnPhone), "about 3 to 6 minutes")
        XCTAssertEqual(LookRules.estimate(1, each: (low: 1, high: 1)), "about 1 minute")
    }

    func testPlayersLookChangesAreChecked() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id
        XCTAssertEqual(TableMoveRules.action(for: .characterLook("  lost an arm ", changed: true), player: ana, live: true, party: party),
                       .characterLook(ana, "lost an arm", changed: true))
        XCTAssertEqual(TableMoveRules.action(for: .characterLook(" ", changed: false), player: ana, live: true, party: party), .none)
        XCTAssertEqual(TableMoveRules.action(for: .characterLook(String(repeating: "a", count: 900), changed: false), player: ana,
                                             live: true, party: party), .characterLook(ana, String(repeating: "a", count: 300), changed: false))
    }

    func testPlaceSheetsAreEmptyOfPeople() {
        XCTAssertTrue(LookRules.placeSheetLayout.contains("No people anywhere"))
        XCTAssertTrue(LookRules.changedSheetPrompt(look: "a burned-out hall", style: "Ink", character: false).hasSuffix(LookRules.placeSheetLayout))
        XCTAssertFalse(LookRules.changedSheetPrompt(look: "older", style: "Ink", character: true).contains("No people"))
    }
}
