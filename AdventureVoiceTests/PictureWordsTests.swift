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

    func testOtherQuotesLoseOnlyTheirMarks() {
        XCTAssertEqual(PictureWords.clean("the captain shouts \"Hold fast!\" at the crew"), "the captain shouts Hold fast! at the crew")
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
