import XCTest

/// Made-up peoples and species look the same in every picture.
final class KindRulesTests: XCTestCase {
    func testMemberLookStartsWithTheKind() {
        let look = KindRules.look("scar over the left eye, grey coat", kindName: "Ashkin", kindLook: "tall, porcelain-white synthetic skin, seamed joints")
        XCTAssertEqual(look, "One of the Ashkin: tall, porcelain-white synthetic skin, seamed joints. scar over the left eye, grey coat")
        XCTAssertEqual(KindRules.look("grey coat", kindName: nil, kindLook: nil), "grey coat")
        XCTAssertEqual(KindRules.look("", kindName: "Ashkin", kindLook: "tall."), "One of the Ashkin: tall.")
    }

    func testOnlyARealChangeIsLocked() {
        XCTAssertFalse(KindRules.isLockedChange(old: nil, new: "tall"))
        XCTAssertFalse(KindRules.isLockedChange(old: "Tall,  silver skin.", new: "tall, silver skin"))
        XCTAssertTrue(KindRules.isLockedChange(old: "tall, silver skin", new: "tall, tanned human skin"))
    }

    func testMemberSheetCopiesTheKindFromPictureOne() {
        let p = KindRules.memberSheetPrompt(name: "Ithren", look: "One of the Ashkin: tall. young", kindName: "Ashkin", style: "Ink")
        XCTAssertTrue(p.hasPrefix("Ink. Character sheet: Ithren"))
        XCTAssertTrue(p.contains("same kind of being as in picture 1"))
        XCTAssertTrue(p.hasSuffix(CharacterPhotoRules.sheetLayout))
    }

    func testAKindKeyNeverClashesWithACharacter() {
        XCTAssertEqual(KindRules.key(for: "The Ashkin"), "the-ashkin-people")
        XCTAssertEqual(KindRules.key(for: "  "), "kind-people")
    }

    func testKindsArePaintedFirst() {
        let order = KindRules.sheetOrder([(key: "ithren", kind: "character"), (key: "ashkin", kind: "species"), (key: "mira", kind: "character")])
        XCTAssertEqual(order, ["ashkin", "ithren", "mira"])
    }

    func testAPhotoNeverMakesAKindHuman() {
        let p = CharacterPhotoRules.describePrompt(name: "Ithren", currentLook: "", kind: "Ashkin")
        XCTAssertTrue(p.contains("one of the Ashkin"))
        XCTAssertTrue(p.contains("never call them human"))
        XCTAssertFalse(CharacterPhotoRules.describePrompt(name: "Mira", currentLook: "").contains("made-up people"))
    }
}
