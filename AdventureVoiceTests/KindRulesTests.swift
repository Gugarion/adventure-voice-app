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
        XCTAssertEqual(member, "One of the Humans: upright people. dark blue eyes", "the kind's name is said once")
        XCTAssertEqual(KindRules.ownLook(member, kindName: "Humans", kindLook: "Humans: upright people, with round ears."), "dark blue eyes")
        // What older builds wrote ("One of the X: X: ...") still comes off, for jobs queued by them.
        XCTAssertEqual(KindRules.ownLook("One of the Humans: Humans: upright people. dark blue eyes", kindName: "Humans",
                                         kindLook: "Humans: upright people, with round ears."), "dark blue eyes")
        // A kind look that is only its name and ears adds nothing; a cut leaves no stray comma.
        XCTAssertEqual(KindRules.look("x", kindName: "Humans", kindLook: "Humans: round ears."), "x")
        XCTAssertEqual(KindRules.ownLook("x", kindName: "Humans", kindLook: "Humans: round ears."), "x")
        XCTAssertEqual(KindRules.sharedWords("Humans: round ears, tall people", kindName: "Humans"), "tall people")
        let plain = KindRules.look("young", kindName: "Ashkin", kindLook: "tall, grey skin.")
        XCTAssertEqual(plain, "One of the Ashkin: tall, grey skin. young")
        XCTAssertEqual(KindRules.ownLook(plain, kindName: "Ashkin", kindLook: "tall, grey skin."), "young")
        var card = KindCard()
        card.mustShow = ["round ears", "no tusks, scales or wings"]
        XCTAssertNil(DossierRules.mustShowLine(kindName: "Humans", look: "", card: card, own: []))
        card.mustShow = ["an ordinary human face and body", "no wings"]
        XCTAssertEqual(DossierRules.mustShowLine(kindName: "Humans", look: "", card: card, own: []), "Like every Humans, this character has an ordinary human face and body.")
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

    func testMemberSheetIsPaintedFromWords() {
        let kindLook = "Ashkin: tall people with porcelain-white synthetic skin, no hair."
        let own = KindRules.ownLook(KindRules.look("young, red sash.", kindName: "Ashkin", kindLook: kindLook), kindName: "Ashkin", kindLook: kindLook)
        XCTAssertEqual(own, "young, red sash.", "the member's own look leads")
        var card = KindCard()
        card.mustShow = ["seamed joints"]
        let p = KindRules.memberSheetPrompt(look: own, kindName: "Ashkin", kindLook: kindLook, style: "Ink",
                                            mustShow: DossierRules.mustShowLine(kindName: "Ashkin", look: "", card: card, own: []))
        // The exact wording tested on both painters (PC regression run, 2026-12-13): no picture, the kind in words.
        XCTAssertEqual(p, "Ink. Full-figure reference painting of young, red sash. This character is one of the Ashkin: tall people with porcelain-white synthetic skin. Like every Ashkin, this character has seamed joints. " + CharacterPhotoRules.sheetLayout(look: own))
        XCTAssertFalse(p.contains("picture 1"))
        XCTAssertFalse(p.contains("Ithren"), "a name in the prompt gets painted as a label")
    }

    func testAHoovedKindsMemberIsNotGivenBoots() {
        let kindLook = "Vell: tall, goat-legged people with hooves."
        let p = KindRules.memberSheetPrompt(look: "an old man, grey cloak.", kindName: "Vell", kindLook: kindLook, style: "Ink")
        XCTAssertTrue(p.contains("Hooves exactly as described"), p)
        XCTAssertFalse(p.contains("Plain closed boots"), p)
        let shod = KindRules.memberSheetPrompt(look: "an old man in tall riding boots.", kindName: "Vell", kindLook: kindLook, style: "Ink")
        XCTAssertTrue(shod.contains("Footwear exactly as described"), "boots in their own look still win")
    }

    func testAMemberWithNothingOfTheirOwnSaysTheKindOnce() {
        let kindLook = "Ashkin: tall people with porcelain-white synthetic skin."
        let own = KindRules.ownLook(KindRules.look("", kindName: "Ashkin", kindLook: kindLook), kindName: "Ashkin", kindLook: kindLook)
        let p = KindRules.memberSheetPrompt(look: own, kindName: "Ashkin", kindLook: kindLook, style: "Ink")
        XCTAssertTrue(p.hasPrefix("Ink. Full-figure reference painting of a character. This character is one of the Ashkin: tall people with porcelain-white synthetic skin. The same character"), p)
    }

    func testAHumanMemberIsOneOfTheHumansWithoutEars() {
        XCTAssertEqual(KindRules.sharedWords("Humans: upright people of ordinary human height, with round ears.", kindName: "Humans"),
                       "upright people of ordinary human height")
        XCTAssertEqual(KindRules.sharedWords("round ears", kindName: "Humans"), "")
        XCTAssertEqual(KindRules.sharedWords(nil, kindName: "Humans"), "")
        let p = KindRules.memberSheetPrompt(look: "an old man", kindName: "Humans", kindLook: "round ears.", style: "Ink")
        XCTAssertTrue(p.hasPrefix("Ink. Full-figure reference painting of an old man. This character is one of the Humans. The same character"), p)
    }

    func testOwnLookFallsBackToTheKind() {
        XCTAssertEqual(KindRules.ownLook(KindRules.look("", kindName: "Ashkin", kindLook: "tall"), kindName: "Ashkin", kindLook: "tall"), "tall")
        XCTAssertEqual(KindRules.ownLook("young", kindName: "Ashkin", kindLook: nil), "young")
    }

    func testAKindKeyNeverClashesWithACharacter() {
        XCTAssertEqual(KindRules.key(for: "The Ashkin"), "the-ashkin-people")
        XCTAssertEqual(KindRules.key(for: "  "), "kind-people")
    }

    func testAPhotoNeverMakesAKindHuman() {
        let p = CharacterPhotoRules.describePrompt(name: "Ithren", currentLook: "", kind: "Ashkin")
        XCTAssertTrue(p.contains("one of the Ashkin"))
        XCTAssertTrue(p.contains("never call them human"))
        XCTAssertFalse(CharacterPhotoRules.describePrompt(name: "Mira", currentLook: "").contains("made-up people"))
    }
}
