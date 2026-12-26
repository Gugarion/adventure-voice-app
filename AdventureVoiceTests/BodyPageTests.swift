import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The "Body" lines on a character's page (Engine/BodyPage.swift).
final class BodyPageTests: XCTestCase {
    private let now = StoryMoment(chapter: 3, turn: 2)

    private func guide(_ look: String, _ change: (inout VisualEntry) -> Void = { _ in }) -> VisualGuide {
        var e = VisualEntry(key: "odile", kind: "character", name: "Odile", look: look)
        change(&e)
        return VisualGuide(entries: [e])
    }

    private func row(_ key: String, _ g: VisualGuide) -> BodyPage.Row? { g.bodyRows("odile", now: now).first { $0.key == key } }

    private func isAdult(_ g: VisualGuide) -> Bool {
        AdultLooks.isKnownAdult(g.person(g.entries[0], look: g.pictureLook(g.entries[0], at: now), at: now))
    }

    func testAnOldCharacterOnlyGetsSuggestions() {
        let g = guide("A woman with red hair, blue coat")
        for k in ["age", "height", "build", "skin"] { XCTAssertEqual(row(k, g)?.source, .proposed, k) }
        XCTAssertEqual(row("gender", g)?.source, .inLook)
        XCTAssertEqual(row("gender", g)?.canEdit, false)
        XCTAssertNil(row("chest", g), "nobody has said her age")
        XCTAssertNil(row("fitness", g))
        XCTAssertEqual(g.entries[0].look, "A woman with red hair, blue coat", "looking at the page saves nothing")
        XCTAssertFalse(isAdult(g))
    }

    func testUsingThemLeavesTheAgeOut() {
        var g = guide("A woman with red hair, blue coat")
        let new = g.proposedBody(g.entries[0], now: now).filter { $0.key != "age" }
        XCTAssertNil(g.stateBody(new, for: "odile"))
        XCTAssertEqual(row("height", g)?.source, .stated)
        XCTAssertEqual(row("age", g)?.source, .proposed)
        XCTAssertTrue(g.entries[0].look.contains("red hair"))
        XCTAssertFalse(isAdult(g))
    }

    func testConfirmingTheAgeMakesItCount() {
        var g = guide("A woman with red hair, blue coat")
        XCTAssertEqual(g.confirmAge(for: "odile", now: now)?.map(\.key), ["age"])
        XCTAssertEqual(row("age", g)?.source, .stated)
        XCTAssertEqual(row("age", g)?.canConfirm, false)
        XCTAssertTrue(isAdult(g))
        XCTAssertEqual(row("chest", g)?.source, .unknown, "never suggested")
        XCTAssertNil(g.confirmAge(for: "odile", now: now))
    }

    func testAnAgeFromElsewhereIsConfirmedAsItIs() {
        var g = guide("A woman of 30 with red hair") { $0.guessed = ["age"] }
        XCTAssertEqual(row("age", g)?.canConfirm, true)
        XCTAssertFalse(isAdult(g))
        XCTAssertEqual(g.confirmAge(for: "odile", now: now), [])
        XCTAssertTrue(isAdult(g))
        XCTAssertEqual(g.entries[0].look, "A woman of 30 with red hair")
    }

    func testAChildIsNeverMadeAnAdult() {
        for look in ["A girl of twelve with red hair", "A girl with red hair"] {
            var g = guide(look)
            XCTAssertNotNil(g.stateBody([LookTrait(key: "age", text: "25 years old"), LookTrait(key: "gender", text: "woman")], for: "odile"), look)
            XCTAssertEqual(g.entries[0].look, look)
            XCTAssertNil(row("chest", g))
        }
    }

    func testAChildsOwnAgeCanBeConfirmed() {
        var g = guide("A girl with red hair")
        XCTAssertEqual(row("age", g)?.canConfirm, true)
        XCTAssertNotNil(g.confirmAge(for: "odile", now: now))
        XCTAssertFalse(isAdult(g))
        XCTAssertNotNil(g.stateBody([LookTrait(key: "age", text: "25 years old")], for: "odile"))
    }

    func testAChildSeenGrownInALaterRewriteIsntConfirmed() {
        let g = guide("A girl of twelve with red hair") {
            $0.layers = [LookLayer(id: "later", label: "Later", start: StoryMoment(chapter: 2), lasts: .permanent, paint: .restated,
                                   text: "A woman in black armour")]
        }
        XCTAssertEqual(row("age", g)?.canConfirm, false)
    }

    func testACorrectionThatMakesAChildAnAdultCantBeConfirmed() {
        var g = guide("A girl of twelve with red hair")
        let old = g.entries[0]
        g.entries[0].setAnchor("A woman of 25 with red hair")
        _ = g.entries[0].settleBody(after: old, clock: nil)
        XCTAssertEqual(g.entries[0].wasChild, true)
        XCTAssertEqual(row("age", g)?.canConfirm, false)
        XCTAssertNil(g.confirmAge(for: "odile", now: now))
        g.entries[0].guessed = nil
        XCTAssertFalse(isAdult(g))
        // Written once more, it's still so.
        let again = g.entries[0]
        g.entries[0].setAnchor("A woman of 30 with red hair")
        _ = g.entries[0].settleBody(after: again, clock: nil)
        XCTAssertFalse(isAdult(g))
    }

    func testAChildsAgeStaysAChilds() {
        var g = guide("Red hair, green eyes")
        XCTAssertNil(g.stateBody([LookTrait(key: "age", text: "12 years old")], for: "odile"))
        XCTAssertEqual(row("age", g)?.value, "12 years old")
        XCTAssertNotNil(g.stateBody([LookTrait(key: "age", text: "30 years old")], for: "odile"))
        XCTAssertNil(g.stateBody([LookTrait(key: "age", text: "14 years old")], for: "odile"))
    }

    func testAnAgeUnderEighteenTakesTheAdultTraitsAway() {
        var g = guide("")
        g.entries[0].setAnchor(traits: [LookTrait(key: "age", text: "30 years old"), LookTrait(key: "gender", text: "woman"),
                                        LookTrait(key: "fitness", text: "fit"), LookTrait(key: "chest", text: "average")])
        XCTAssertNotNil(row("chest", g))
        XCTAssertNil(g.stateBody([LookTrait(key: "age", text: "15 years old")], for: "odile"))
        XCTAssertTrue(Set(g.entries[0].anchorTraits.map(\.key)).isDisjoint(with: BodyFacts.adultOnly))
        XCTAssertNil(row("chest", g))
    }

    func testAHiddenYearOfBirthIsntShown() {
        let g = guide("Red hair, looks about 30") { $0.born = 700; $0.ageHidden = true }
        var timed = g
        timed.clock = StoryClock()
        timed.clock?.set(1000, from: 1)
        XCTAssertFalse(timed.bodyRows("odile", now: now).contains { $0.value?.contains("300") == true })
        timed.entries[0].ageHidden = nil
        XCTAssertEqual(row("age", timed)?.value, "300 years old")
        XCTAssertEqual(row("age", timed)?.canEdit, false)
    }

    func testAWholeRewriteFromAnOlderStoryKeepsWhatThePlayerSaid() {
        var g = guide("A woman of 30 with red hair") {
            $0.layers = [LookLayer(id: "later", label: "Later", start: StoryMoment(chapter: 2), lasts: .permanent, paint: .restated,
                                   text: "A muscular woman in black armour")]
        }
        XCTAssertEqual(row("build", g)?.source, .inLook)
        XCTAssertNil(g.stateBody([LookTrait(key: "height", text: "172 cm tall")], for: "odile"))
        XCTAssertEqual(row("height", g)?.value, "172 cm tall")
        let look = g.pictureLook(g.entries[0], at: now)
        XCTAssertTrue(look.contains("172 cm tall") && look.contains("black armour"), look)
    }

    func testOnlyCharactersHaveABody() {
        var g = guide("A tall stone gate")
        g.entries[0].kind = "place"
        XCTAssertTrue(g.bodyRows("odile", now: now).isEmpty)
        let raven = guide("a raven with glossy black feathers")
        XCTAssertEqual(raven.bodyRows("odile", now: now).map(\.key), ["age", "height", "build", "skin"])
        XCTAssertFalse(raven.bodyRows("odile", now: now).contains { $0.canConfirm })
    }
}
