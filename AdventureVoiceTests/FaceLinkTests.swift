import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A player's character is found in the story's character list by name, so their reaction faces are drawn
/// from its look.
final class FaceLinkTests: XCTestCase {
    let entries = [(key: "mara", name: "Mara Linden"), (key: "oren", name: "Oren"), (key: "kel1", name: "Kel Danner"),
                   (key: "kel2", name: "Kel Arno")]

    func testLinkingByName() {
        XCTAssertEqual(ReactionFaceRules.characterKey(for: "Mara Linden", entries: entries), "mara")
        XCTAssertEqual(ReactionFaceRules.characterKey(for: "mara linden", entries: entries), "mara")
        XCTAssertEqual(ReactionFaceRules.characterKey(for: "Mara", entries: entries), "mara", "a unique first name")
        XCTAssertEqual(ReactionFaceRules.characterKey(for: "oren", entries: entries), "oren", "the key itself")
        XCTAssertNil(ReactionFaceRules.characterKey(for: "Kel", entries: entries), "two Kels: unclear")
        XCTAssertNil(ReactionFaceRules.characterKey(for: "Nobody", entries: entries))
        XCTAssertNil(ReactionFaceRules.characterKey(for: " ", entries: entries))
    }
}
