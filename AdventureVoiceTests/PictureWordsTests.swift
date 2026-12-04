import XCTest

/// No writing ends up in the pictures: quoted words on surfaces are dropped, quote marks go, and every prompt
/// ends by saying the picture has no writing.
final class PictureWordsTests: XCTestCase {
    func testWordsMeantForASurfaceAreDropped() {
        XCTAssertEqual(PictureWords.clean("A tavern sign reading \"The Rusty Anchor\" swings in the wind."),
                       "A tavern sign swings in the wind.")
        XCTAssertEqual(PictureWords.clean("a crate stamped “PROPERTY OF THE CROWN”, half open"), "a crate, half open")
        XCTAssertEqual(PictureWords.clean("a banner that says 'Freedom' over the gate"), "a banner over the gate")
        XCTAssertEqual(PictureWords.clean("a door marked with the words \"Keep out\""), "a door")
        XCTAssertEqual(PictureWords.clean("a book titled «Tides» on the desk"), "a book on the desk")
    }

    func testSpokenWordsGoQuotedOrNot() {
        // The PC test: "as Pip shouts Look out!" was painted on a sign every time.
        XCTAssertEqual(PictureWords.clean("a sign reading \"The Gilded Gull\" as Pip shouts \"Look out!\" from the dock"),
                       "a sign as Pip shouts from the dock")
        XCTAssertEqual(PictureWords.clean("as Pip shouts Look out! from the dock"), "as Pip shouts from the dock")
        XCTAssertEqual(PictureWords.clean("Pip shouts: Look out, Captain! The rope snaps."), "Pip shouts. The rope snaps.")
        XCTAssertEqual(PictureWords.clean("the captain says, \"We sail at dawn,\" and turns away"), "the captain says and turns away")
        XCTAssertEqual(PictureWords.clean("Rook says, \"Go.\" Pip runs."), "Rook says. Pip runs.")
    }

    func testNamesOnSignsGo() {
        XCTAssertEqual(PictureWords.clean("Rook squints at the Gilded Gull's sign"), "Rook squints at the sign")
        XCTAssertEqual(PictureWords.clean("a banner for the Iron Fleet flaps"), "a banner flaps")
        XCTAssertEqual(PictureWords.clean("a map labelled Port of Saints on the table"), "a map on the table")
        XCTAssertEqual(PictureWords.clean("A sign reads The Rusty Anchor."), "A sign.")
    }

    func testOrdinaryWordsStay() {
        XCTAssertEqual(PictureWords.clean("Mara asks Ben to hold the rope."), "Mara asks Ben to hold the rope.")
        XCTAssertEqual(PictureWords.clean("a wall painted with Roman murals"), "a wall painted with Roman murals")
        XCTAssertEqual(PictureWords.clean("the guards' post by the old mill"), "the guards' post by the old mill")
    }

    func testEveryPromptEndsSayingThereIsNoWriting() {
        let p = PictureWords.ready("Oil painting. A storm over the harbour")
        XCTAssertEqual(p, "Oil painting. A storm over the harbour. " + PictureWords.noWriting)
        XCTAssertEqual(PictureWords.ready(""), PictureWords.noWriting)
        XCTAssertFalse(PictureWords.noWriting.contains("\""))
    }

    func testSheetsAndFacesCarryNoNamesOrHeadings() {
        let sheet = CharacterPhotoRules.sheetPrompt(name: "Mira", look: "tall smuggler", style: "Ink")
        let face = ReactionFaceRules.prompt(name: "Mira", look: "tall smuggler", style: "Ink", expression: .smirking, fromPhoto: false)
        for p in [sheet, face, CharacterPhotoRules.sheetLayout] {
            XCTAssertFalse(p.contains("Mira"), p)
            XCTAssertFalse(p.localizedCaseInsensitiveContains("character sheet"), p)
            XCTAssertFalse(p.localizedCaseInsensitiveContains("turnaround"), p)
        }
    }
}
