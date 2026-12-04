import XCTest

/// A player's character is found in the story's character list by name, so faces get painted from its picture,
/// and the Players page says plainly why faces haven't appeared.
final class FaceLinkTests: XCTestCase {
    let entries = [(key: "mara", name: "Mara Voss"), (key: "oren", name: "Oren"), (key: "kel1", name: "Kel Danner"),
                   (key: "kel2", name: "Kel Arno")]

    func testLinkingByName() {
        XCTAssertEqual(ReactionFaceRules.characterKey(for: "Mara Voss", entries: entries), "mara")
        XCTAssertEqual(ReactionFaceRules.characterKey(for: "mara voss", entries: entries), "mara")
        XCTAssertEqual(ReactionFaceRules.characterKey(for: "Mara", entries: entries), "mara", "a unique first name")
        XCTAssertEqual(ReactionFaceRules.characterKey(for: "oren", entries: entries), "oren", "the key itself")
        XCTAssertNil(ReactionFaceRules.characterKey(for: "Kel", entries: entries), "two Kels: unclear")
        XCTAssertNil(ReactionFaceRules.characterKey(for: "Nobody", entries: entries))
        XCTAssertNil(ReactionFaceRules.characterKey(for: " ", entries: entries))
    }

    func testWhyNoFacesYet() {
        func why(on: Bool = true, table: Bool = true, canPaint: Bool = true, character: String = "Mara", linked: Bool = true,
                 hasReference: Bool = true, painted: Int = 0) -> String {
            ReactionFaceRules.waitingReason(on: on, table: table, canPaint: canPaint, character: character, linked: linked,
                                            hasReference: hasReference, painted: painted, total: 12)
        }
        XCTAssertTrue(why(on: false).contains("off"))
        XCTAssertTrue(why(table: false).contains("two or more"))
        XCTAssertTrue(why(canPaint: false).contains("Qwen Image Edit"))
        XCTAssertTrue(why(linked: false).contains("isn't in the story's character list"))
        XCTAssertTrue(why(hasReference: false).contains("reference picture"))
        XCTAssertEqual(why(painted: 5), "5 of 12 faces painted. The rest are on the picture list.")
        XCTAssertEqual(why(painted: 12), "All 12 faces are painted.")
    }
}
