import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Looks that change over a story, and redrawing pictures after a change.
final class LookRulesTests: XCTestCase {
    private let young = LookEra(from: 1, look: "young, two arms", referenceImage: "sheet-a.png", sheet: true)
    private let scarred = LookEra(from: 4, look: "scarred, two arms", referenceImage: "sheet-b.png", sheet: true)

    func testEachChapterUsesTheLookItHad() {
        let earlier = [young, scarred]
        XCTAssertEqual(LookRules.era(at: 1, since: 7, earlier: earlier), 0)
        XCTAssertEqual(LookRules.era(at: 3, since: 7, earlier: earlier), 0)
        XCTAssertEqual(LookRules.era(at: 4, since: 7, earlier: earlier), 1)
        XCTAssertEqual(LookRules.era(at: 6, since: 7, earlier: earlier), 1)
        XCTAssertNil(LookRules.era(at: 7, since: 7, earlier: earlier))       // the current look
        XCTAssertNil(LookRules.era(at: 2, since: nil, earlier: []))          // never changed
        XCTAssertNil(LookRules.era(at: 2, since: 5, earlier: []))
    }

    func testAChangeKeepsTheOldLook() {
        let current = LookEra(from: 0, look: "one arm", referenceImage: "sheet-c.png", sheet: true)
        let list = LookRules.archive(current: current, since: 7, into: [young, scarred], changingIn: 9)
        XCTAssertEqual(list.map(\.from), [1, 4, 7])
        XCTAssertEqual(list.last?.look, "one arm")
        XCTAssertEqual(list.last?.referenceImage, "sheet-c.png")
        // A second change in the chapter the look started just replaces it.
        XCTAssertEqual(LookRules.archive(current: current, since: 7, into: [young, scarred], changingIn: 7), [young, scarred])
        // The first change: the look from the start becomes chapter 1's.
        XCTAssertEqual(LookRules.archive(current: current, since: nil, into: [], changingIn: 3).map(\.from), [1])
    }

    func testSpansReadNaturally() {
        XCTAssertEqual(LookRules.span(from: 1, until: 4), "Chapters 1 to 3")
        XCTAssertEqual(LookRules.span(from: 3, until: 4), "Chapter 3")
        XCTAssertEqual(LookRules.span(from: 5, until: nil), "From chapter 5")
        XCTAssertEqual(LookRules.span(from: 1, until: nil), "From the start")
    }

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
