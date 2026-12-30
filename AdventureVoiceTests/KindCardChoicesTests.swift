import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// What a people's card shows the host: details in both lists, each answer tried on a copy, and what can be put back.
final class KindCardChoicesTests: XCTestCase {
    private func people(_ look: String, must: [String] = [], _ varies: [String: String]) -> VisualEntry {
        VisualEntry(key: "sillari", kind: KindRules.kind, name: "Sillari", traits: [LookTrait(key: LookFacts.prose, text: look, by: .player)],
                    card: KindCard(mustShow: must, varies: varies, by: .player))
    }

    func testARangeLosesOneAspect() {
        func left(_ range: String, _ a: KindSplit.Aspect) -> String? { KindSplit.range(range, without: a) }
        XCTAssertEqual(left("black or silver; short to long", .colour), "short to long")
        XCTAssertEqual(left("black or silver; short to long", .length), "black or silver")
        XCTAssertEqual(left("black, deep auburn, ash-blond or silver; cropped to waist-long", .colour), "cropped to waist-long")
        XCTAssertEqual(left("long black or short red", .colour), "long or short")
        XCTAssertEqual(left("short, black, long", .colour), "short, long")
        XCTAssertEqual(left("curly; black, red; long", .colour), "curly; long")
        XCTAssertEqual(left("any colour, any length", .colour), "any length")
        XCTAssertEqual(left("black and silver", .colour), "")
        XCTAssertEqual(left("braided or loose; black", .colour), "braided or loose")
        XCTAssertNil(left("black at the tips; long", .colour), "what is at the tips?")
    }

    func testBothAnswersOnTheHostsOwnCard() throws {
        let e = people("Tall people with silver hair", must: ["silver hair"], ["hair": "black or silver; short to long"])
        XCTAssertEqual(e.openOverlaps, [], "the DM isn't asked about it")
        let c = try XCTUnwrap(e.cardConflicts.first)
        XCTAssertEqual(e.cardConflicts.count, 1, "two places, one row")
        XCTAssertEqual(c.title, "Hair colour")
        XCTAssertEqual(c.shared, "silver hair")
        XCTAssertEqual(c.same?.card?.varies, ["hair": "short to long"])
        XCTAssertEqual(c.same?.look, e.look)
        XCTAssertEqual(c.same?.cardConflicts, [])
        XCTAssertEqual(c.differ?.look, "Tall people")
        XCTAssertEqual(c.differ?.card?.mustShow, [])
        XCTAssertEqual(c.differ?.card?.varies, ["hair": "black or silver; short to long"])
        XCTAssertEqual(c.differ?.cardConflicts, [])
        XCTAssertEqual(c.differ?.cardMoves.map(\.was), ["silver hair"], "one row for both places")
    }

    func testAnAnswerThatCantBeDoneIsNotOffered() throws {
        let c = try XCTUnwrap(people("Tall people with silver hair", ["hair": "black at the tips; long"]).cardConflicts.first)
        XCTAssertNil(c.same)
        XCTAssertEqual(c.differ?.card?.varies, ["hair": "black at the tips; long, silver"])
        let only = try XCTUnwrap(people("silver hair", ["hair": "black or silver"]).cardConflicts.first)
        XCTAssertNil(only.differ, "nothing would be left of the look")
        XCTAssertEqual(only.same?.card?.varies, [:])
    }

    func testATraitThatNamesItKeepsItsName() throws {
        let c = try XCTUnwrap(people("Tall people with curled horns", ["horn shape": "curled or straight"]).cardConflicts.first)
        XCTAssertEqual(c.title, "Horn shape")
        XCTAssertEqual(c.same?.card?.varies, [:])
    }

    func testPuttingBackEitherWay() throws {
        let e = people("Tall people with silver hair", ["hair": "black or silver"])
        let c = try XCTUnwrap(e.cardConflicts.first)
        for answer in [c.same, c.differ] {
            var back = try XCTUnwrap(answer)
            let m = try XCTUnwrap(back.cardMoves.first)
            back.putBack(m)
            XCTAssertEqual(back.look, e.look)
            XCTAssertEqual(back.card, e.card)
            XCTAssertEqual(back.cardMoves, [])
        }
    }

    func testEveryPlaceGoesBackAtOnce() throws {
        for must in ["silver hair", "white hair"] {
            let e = people("Tall people with silver hair", must: ["tusks", must], ["hair": "black or red"])
            var back = try XCTUnwrap(e.cardConflicts.first?.differ)
            XCTAssertEqual(back.card?.mustShow, ["tusks"])
            XCTAssertNotEqual(back.card?.varies, e.card?.varies, "the words joined the range")
            let row = try XCTUnwrap(back.cardMoves.first)
            XCTAssertEqual(back.cardMoves.count, 1)
            XCTAssertEqual(Set(back.wordsMoved(row).components(separatedBy: ", ")), ["silver hair", must])
            back.putBackAll(row)
            XCTAssertEqual(back.look, e.look)
            XCTAssertEqual(back.card, e.card, "the marks, the range as typed, and nothing left to put back")
        }
    }

    func testARangeTypedSinceStaysWhenWordsGoBack() throws {
        var e = try XCTUnwrap(people("Tall people with silver hair", ["hair": "black or red"]).cardConflicts.first?.differ)
        e.card?.varies = ["hair": "black, silver or green"]
        e.putBackAll(try XCTUnwrap(e.cardMoves.first))
        XCTAssertEqual(e.look, "Tall people with silver hair")
        XCTAssertEqual(e.card?.varies, ["hair": "black, silver or green"])
    }

    func testWhatHasChangedSinceIsNotOffered() throws {
        let c = try XCTUnwrap(people("Tall people with silver hair", ["hair": "black or silver"]).cardConflicts.first)
        var same = try XCTUnwrap(c.same), differ = try XCTUnwrap(c.differ)
        same.card?.varies = ["hair": "red or green"]
        XCTAssertEqual(same.cardMoves, [], "it would write over the new range")
        differ.card?.varies = ["hair": "red or green"]
        XCTAssertEqual(differ.cardMoves, [])
    }
}
