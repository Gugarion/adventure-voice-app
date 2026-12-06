import XCTest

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
        XCTAssertTrue(p.hasSuffix(CharacterPhotoRules.sheetLayout))
        XCTAssertTrue(CharacterPhotoRules.sheetLayout.contains("about eight heads tall"))
        XCTAssertTrue(CharacterPhotoRules.sheetLayout.contains("identical face"))
        XCTAssertTrue(CharacterPhotoRules.sheetLayout.contains("footwear in every view"))
        XCTAssertFalse(CharacterPhotoRules.sheetLayout.contains("small feet"))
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
