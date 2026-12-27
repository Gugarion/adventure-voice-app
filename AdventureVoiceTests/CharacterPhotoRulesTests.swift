import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Characters drawn from a player's photo.
final class CharacterPhotoRulesTests: XCTestCase {
    func testPhotosAreKeptAtAboutOneMegapixel() {
        let big = CharacterPhotoRules.fittedSize(width: 4032, height: 3024)
        XCTAssertLessThanOrEqual(big.width * big.height, CharacterPhotoRules.maxPixels)
        XCTAssertGreaterThan(big.width * big.height, 990_000)
        XCTAssertEqual(Double(big.width) / Double(big.height), 4032.0 / 3024.0, accuracy: 0.01)
        XCTAssertTrue(CharacterPhotoRules.fittedSize(width: 800, height: 600) == (800, 600))   // never scaled up
        XCTAssertTrue(CharacterPhotoRules.fittedSize(width: 0, height: 600) == (0, 0))
    }

    func testOnlyReasonablePhotosComeFromOtherPhones() {
        XCTAssertTrue(CharacterPhotoRules.acceptable(byteCount: 300_000))
        XCTAssertFalse(CharacterPhotoRules.acceptable(byteCount: 0))
        XCTAssertFalse(CharacterPhotoRules.acceptable(byteCount: 10_000_000))
    }

    func testSheetPromptKeepsTheLikeness() {
        let p = CharacterPhotoRules.sheetPrompt(name: "Mira", look: "tall smuggler in a long coat", style: "Oil painting")
        XCTAssertTrue(p.hasPrefix("Oil painting."))
        XCTAssertTrue(p.contains("person in picture 1 into tall smuggler in a long coat"))
        XCTAssertFalse(p.contains("Mira"), "a name in the prompt gets painted as a label")
        XCTAssertTrue(p.contains("face shape, hair, skin tone and build"))
        XCTAssertTrue(p.hasSuffix(CharacterPhotoRules.sheetLayout(look: "tall smuggler in a long coat")))
        XCTAssertTrue(p.contains("Natural proportions for their age"), "nothing says this is an adult")
        XCTAssertTrue(p.contains("identical face"))
    }

    func testWithoutAStyleTheSheetStartsWithThePainting() {
        // The PC puts the style last: the sheet's words then start with the painting itself.
        let p = CharacterPhotoRules.sheetPrompt(name: "Mira", look: "tall smuggler", style: "")
        XCTAssertTrue(p.hasPrefix("Full-figure reference painting: turn the person"), p)
        let member = KindRules.memberSheetPrompt(look: "an old man", kindName: "Vell", kindLook: "grey skin.", style: "")
        XCTAssertTrue(member.hasPrefix("Full-figure reference painting of an old man."), member)
        XCTAssertEqual(CharacterPhotoRules.styled("Ink", "A body."), "Ink. A body.")
        XCTAssertEqual(CharacterPhotoRules.styled("Ink.", "A body."), "Ink. A body.")
    }

    func testTheStyleLastComesAfterTheNoWritingLine() {
        let p = PictureWords.ready("Full-figure reference painting of a tall smuggler", styleLast: "Oil painting, warm")
        XCTAssertTrue(p.hasPrefix("Full-figure reference painting of a tall smuggler. "), p)
        XCTAssertTrue(p.hasSuffix(PictureWords.noWriting + " Oil painting, warm."), p)
        XCTAssertEqual(PictureWords.ready("A body", styleLast: ""), PictureWords.ready("A body"))
    }

    func testTheSheetDecidesTheFeetFromTheLook() {
        XCTAssertEqual(CharacterPhotoRules.feet("tall woman, white linen robe, leather sandals"), .worn)
        XCTAssertEqual(CharacterPhotoRules.feet("grey-furred fox-person, bare paws, red scarf"), .bare)
        XCTAssertEqual(CharacterPhotoRules.feet("barefoot girl in a patched dress"), .bare)
        XCTAssertEqual(CharacterPhotoRules.feet("horned goat-man with cloven hooves"), .bare)
        XCTAssertEqual(CharacterPhotoRules.feet("fox-person with paws, in tall riding boots"), .worn)
        XCTAssertEqual(CharacterPhotoRules.feet("wiry young man, green tunic, brown trousers"), .unnamed)
        let bare = CharacterPhotoRules.sheetLayout(look: "fox-person, bare paws")
        XCTAssertFalse(bare.localizedCaseInsensitiveContains("boot"), bare)
        XCTAssertFalse(bare.localizedCaseInsensitiveContains("footwear in every view"), bare)
        XCTAssertTrue(bare.contains("no footwear of any kind"), bare)
        XCTAssertFalse(CharacterPhotoRules.sheetLayout(look: "tall woman, sandals").localizedCaseInsensitiveContains("boot"))
        for look in ["tall woman, sandals", "fox-person, bare paws", "young man, green tunic"] {
            let l = CharacterPhotoRules.sheetLayout(look: look)
            XCTAssertFalse(l.contains("small feet"), l)
            XCTAssertEqual(l.contains("about eight heads tall"), !look.contains("fox"), l)
        }
        XCTAssertTrue(CharacterPhotoRules.sheetLayout(look: "young man, green tunic").contains("Plain closed boots"))
        // Bare feet are only what the look says: no paws or hooves for a barefoot woman.
        let barefoot = CharacterPhotoRules.sheetLayout(look: "young woman, linen shift, barefoot")
        XCTAssertTrue(barefoot.contains("Bare human feet exactly as described"), barefoot)
        XCTAssertFalse(barefoot.contains("paws") || barefoot.contains("hooves"), barefoot)
        XCTAssertEqual(CharacterPhotoRules.bareFeet("horned goat-man with cloven hooves"), "Hooves")
        XCTAssertEqual(CharacterPhotoRules.bareFeet("fox-person, bare paws"), "Bare paws")
    }

    func testDescriptionKeepsCostumeAndNeverIdentifies() {
        let p = CharacterPhotoRules.describePrompt(name: "Mira", currentLook: "long blue coat")
        XCTAssertTrue(p.contains("Never name or guess who the person is"))
        XCTAssertTrue(p.contains("Current look: long blue coat"))
        XCTAssertFalse(CharacterPhotoRules.describePrompt(name: "Mira", currentLook: "").contains("Current look"))
    }

    func testRepliesBecomeOneLineLooks() {
        XCTAssertEqual(CharacterPhotoRules.cleanLook("Look: \"lean build, short dark curls,\nwarm brown skin\"\n"),
                       "lean build, short dark curls, warm brown skin")
        XCTAssertEqual(CharacterPhotoRules.cleanLook(String(repeating: "a", count: 900)).count, 500)
        // Over the limit, the look ends at its last whole phrase, never mid-phrase.
        let long = (1...40).map { "trait number \($0) here" }.joined(separator: ", ")
        let kept = CharacterPhotoRules.cleanLook(long)
        XCTAssertLessThanOrEqual(kept.count, 500)
        XCTAssertTrue(long.hasPrefix(kept))
        XCTAssertTrue(kept.hasSuffix(" here"), kept)
        let sentences = String(repeating: "A plain grey cloak. ", count: 30)
        XCTAssertTrue(CharacterPhotoRules.cleanLook(sentences).hasSuffix("grey cloak."))
        // A cut right on a phrase break keeps the last phrase.
        let exact = String(repeating: "x", count: 486) + ", a grey cloak"
        XCTAssertEqual(exact.count, 500)
        XCTAssertEqual(CharacterPhotoRules.cleanLook(exact + ", more words here"), exact)
        // A point between digits is no phrase break; one long phrase ends at a whole word, not "with".
        let tall = String(repeating: "z", count: 200) + ", 5.5 feet tall " + String(repeating: "worn with ", count: 40)
        let kept2 = CharacterPhotoRules.cleanLook(tall)
        XCTAssertTrue(kept2.hasSuffix("worn"), kept2)
        XCTAssertTrue(kept2.contains("5.5 feet"))
        XCTAssertEqual(CharacterPhotoRules.cleanLook("  \n "), "")
    }

    func testPhotosNeverSync() {
        XCTAssertFalse(CloudRules.syncs("Stories/abc/art/photo-1234.jpg"))
        XCTAssertTrue(CloudRules.syncs("Stories/abc/art/sheet-1234.png"))
    }

    func testPhotosFromOtherPhonesAreChecked() {
        var party = Party()
        party.players = [PartyPlayer(name: "Host"), PartyPlayer(name: "Ana")]
        let ana = party.players[1].id, photo = Data(repeating: 1, count: 300_000)
        XCTAssertEqual(TableMoveRules.action(for: .characterPhoto(photo), player: ana, live: true, party: party), .characterPhoto(ana, photo))
        XCTAssertEqual(TableMoveRules.action(for: .characterPhoto(Data(count: 5_000_000)), player: ana, live: true, party: party), .none)
    }

    func testSheetCanvasIsWideAndTallEnough() {
        for size in [CharacterPhotoRules.sheetSize, CharacterPhotoRules.smallerSheetSize] {
            XCTAssertEqual(size.width % 16, 0)
            XCTAssertEqual(size.height % 16, 0)
            XCTAssertEqual(Double(size.width) / Double(size.height), 1.5, accuracy: 0.01)
        }
        XCTAssertGreaterThanOrEqual(CharacterPhotoRules.sheetSize.height, 832)
    }

    /// A joined player is told where their photo goes before it's sent: to the host, who can see it, on to
    /// Anthropic and the host's PC, and never to the other players.
    func testAJoinedPlayerIsToldWhoGetsTheirPhoto() {
        XCTAssertTrue(CharacterPhotoRules.toHostTitle.contains("host"))
        for text in [CharacterPhotoRules.toHostMessage, CharacterPhotoRules.toHostFooter(who: "Your character")] {
            for word in ["host", "can see", "Anthropic", "PC", "other players never see"] {
                XCTAssertTrue(text.contains(word) || text.contains("can look at it") && word == "can see", "\(word) is missing from: \(text)")
            }
        }
    }
}
