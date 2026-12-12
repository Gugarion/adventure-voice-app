import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Made-up peoples and species look the same in every picture.
final class KindRulesTests: XCTestCase {
    func testMemberLookStartsWithTheKind() {
        let look = KindRules.look("scar over the left eye, grey coat", kindName: "Ashkin", kindLook: "tall, porcelain-white synthetic skin, seamed joints")
        XCTAssertEqual(look, "One of the Ashkin: tall, porcelain-white synthetic skin, seamed joints. scar over the left eye, grey coat")
        XCTAssertEqual(KindRules.look("grey coat", kindName: nil, kindLook: nil), "grey coat")
        XCTAssertEqual(KindRules.look("", kindName: "Ashkin", kindLook: "tall."), "One of the Ashkin: tall.")
    }

    func testHumanEarsAndMissingThingsStayOutOfPictures() {
        XCTAssertEqual(KindRules.paintable("Humans: upright people of ordinary human height, with round ears.", kindName: "Humans"),
                       "Humans: upright people of ordinary human height.")
        XCTAssertEqual(KindRules.paintable("round ears", kindName: "Humans"), "")
        XCTAssertEqual(KindRules.paintable("no tusks, scales or wings", kindName: "Humans"), "")
        XCTAssertEqual(KindRules.paintable("tall people, no tails. Grey skin", kindName: "Ashkin"), "tall people. Grey skin")
        // Only plain human ears go, and only for humans: a bear-folk's round ears are theirs.
        XCTAssertEqual(KindRules.paintable("small round ears, brown fur", kindName: "Ursani"), "small round ears, brown fur")
        XCTAssertEqual(KindRules.paintable("long pointed ears", kindName: "Humans"), "long pointed ears")
        XCTAssertTrue(KindRules.isHuman("humans") && KindRules.isHuman("Humankind") && !KindRules.isHuman("Half-humans"))
        for name in ["Northern Humans", "Humans of the Vale", "Humanfolk", "Human folk", "The Men", "Mankind"] {
            XCTAssertTrue(KindRules.isHuman(name), name)
        }
        for name in ["Half humans", "Stone Men", "Humanoid lizards", "Elves", "Beast-men", "Human-eaters"] {
            XCTAssertFalse(KindRules.isHuman(name), name)
        }
        let member = KindRules.look("dark blue eyes", kindName: "Humans", kindLook: "Humans: upright people, with round ears.")
        XCTAssertEqual(member, "One of the Humans: Humans: upright people. dark blue eyes")
        XCTAssertEqual(KindRules.ownLook(member, kindName: "Humans", kindLook: "Humans: upright people, with round ears."), "dark blue eyes")
        var card = KindCard()
        card.mustShow = ["round ears", "no tusks, scales or wings"]
        XCTAssertNil(DossierRules.mustShowLine(kindName: "Humans", card: card))
        card.mustShow = ["an ordinary human face and body", "no wings"]
        XCTAssertEqual(DossierRules.mustShowLine(kindName: "Humans", card: card), "Like every Humans, this character has an ordinary human face and body.")
    }

    func testAHumanKindSheetWithoutClothesGetsOnePlainOutfit() {
        let plain = KindRules.ownSheetLook("Humans: upright people of ordinary human height, with round ears.", kindName: "Humans")
        XCTAssertEqual(plain, "Humans: upright people of ordinary human height. Dressed in one simple everyday outfit: a plain shirt, a plain jerkin and plain trousers.")
        XCTAssertEqual(KindRules.ownSheetLook("people of every build, in practical wool and linen", kindName: "Humans"),
                       "people of every build, in practical wool and linen")
        XCTAssertEqual(KindRules.ownSheetLook("lizard folk with scaled skin", kindName: "Saurin"), "lizard folk with scaled skin")
    }

    func testOnlyARealChangeIsLocked() {
        XCTAssertFalse(KindRules.isLockedChange(old: nil, new: "tall"))
        XCTAssertFalse(KindRules.isLockedChange(old: "Tall,  silver skin.", new: "tall, silver skin"))
        XCTAssertTrue(KindRules.isLockedChange(old: "tall, silver skin", new: "tall, tanned human skin"))
    }

    func testMemberSheetCopiesTheKindFromPictureOne() {
        let own = KindRules.ownLook(KindRules.look("young, red sash.", kindName: "Ashkin", kindLook: "tall"), kindName: "Ashkin", kindLook: "tall")
        XCTAssertEqual(own, "young, red sash.", "the kind's look stays out of the member's sheet")
        let p = KindRules.memberSheetPrompt(look: own, kindName: "Ashkin", style: "Ink")
        XCTAssertTrue(p.hasPrefix("Ink. Full-figure reference painting of young, red sash. This character"), p)
        XCTAssertTrue(p.contains("This character is one of the Ashkin, the same species as the being in picture 1"))
        XCTAssertFalse(p.contains("Ithren"), "a name in the prompt gets painted as a label")
        XCTAssertTrue(p.contains("keep only the species traits"))
        XCTAssertTrue(p.contains("Everything else follows this description, not picture 1"))
        XCTAssertTrue(p.hasSuffix(CharacterPhotoRules.sheetLayout(look: own)))
    }

    func testOwnLookFallsBackToTheKind() {
        XCTAssertEqual(KindRules.ownLook(KindRules.look("", kindName: "Ashkin", kindLook: "tall"), kindName: "Ashkin", kindLook: "tall"), "tall")
        XCTAssertEqual(KindRules.ownLook("young", kindName: "Ashkin", kindLook: nil), "young")
    }

    func testHeadCropWithoutAFaceIsTheTopOfTheFrontView() {
        let r = KindRules.headCrop(width: 1248, height: 832, faces: [])
        XCTAssertEqual(r.width, r.height)
        XCTAssertEqual(r.minY, 0)
        XCTAssertLessThanOrEqual(r.maxX, 416)
        XCTAssertEqual(r.width, (832 * 0.32).rounded())
    }

    func testHeadCropUsesTheFrontViewsFace() {
        // A face 60 px high, centred at (200, 120) from the top-left; another in the middle view is ignored.
        let front = CGRect(x: 185.0 / 1248, y: 1 - (120.0 + 30) / 832, width: 30.0 / 1248, height: 60.0 / 832)
        let middle = CGRect(x: 0.5, y: 0.8, width: 0.03, height: 0.09)
        let r = KindRules.headCrop(width: 1248, height: 832, faces: [middle, front])
        XCTAssertEqual(r.width, 156)
        XCTAssertEqual(r.midX, 200, accuracy: 2)
        XCTAssertGreaterThan(r.midY, 120)
        XCTAssertGreaterThanOrEqual(r.minY, 0)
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
