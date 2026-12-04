import XCTest

/// No writing ends up in the pictures: quoted words on surfaces are dropped, quote marks go, and every prompt
/// ends by saying the picture has no writing.
final class PictureWordsTests: XCTestCase {
    func testWordsMeantForASurfaceAreDropped() {
        XCTAssertEqual(PictureWords.clean("A tavern sign reading \"The Rusty Anchor\" swings in the wind."),
                       "A tavern sign that shows only a painted anchor swings in the wind.")
        XCTAssertEqual(PictureWords.clean("a crate stamped “PROPERTY OF THE CROWN”, half open"), "a crate, half open")
        XCTAssertEqual(PictureWords.clean("a banner that says 'Freedom' over the gate"), "a blank banner over the gate")
        XCTAssertEqual(PictureWords.clean("a door marked with the words \"Keep out\""), "a door")
        XCTAssertEqual(PictureWords.clean("a book titled «Tides» on the desk"), "a book on the desk")
    }

    func testSpokenWordsGoQuotedOrNot() {
        // The PC test: "as Pip shouts Look out!" was painted on a sign every time.
        XCTAssertEqual(PictureWords.clean("a sign reading \"The Gilded Gull\" as Pip shouts \"Look out!\" from the dock"),
                       "a sign that shows only a painted gull as Pip shouts from the dock")
        XCTAssertEqual(PictureWords.clean("as Pip shouts Look out! from the dock"), "as Pip shouts from the dock")
        XCTAssertEqual(PictureWords.clean("Pip shouts: Look out, Captain! The rope snaps."), "Pip shouts. The rope snaps.")
        XCTAssertEqual(PictureWords.clean("the captain says, \"We sail at dawn,\" and turns away"), "the captain says and turns away")
        XCTAssertEqual(PictureWords.clean("Rook says, \"Go.\" Pip runs."), "Rook says. Pip runs.")
    }

    func testNamesOnSignsGo() {
        XCTAssertEqual(PictureWords.clean("Rook squints at the Gilded Gull's sign"), "Rook squints at the sign that shows only a painted gull")
        XCTAssertEqual(PictureWords.clean("a map labelled Port of Saints on the table"), "a blank map on the table")
        XCTAssertEqual(PictureWords.clean("A sign reads The Rusty Anchor."), "A sign that shows only a painted anchor.")
    }

    /// The PC test: with every word gone, a sign still got lettered with nearby words ("WEATHER PLAHLE"). A blank
    /// sign, or one showing only a picture, came out clean.
    func testSignsAreBlankOrShowOnlyAPicture() {
        // With an emblem, wear-and-tear words before the sign go too ("weathered" was lettered on it once in 3).
        XCTAssertEqual(PictureWords.clean("Rook points at a weathered tavern sign reading \"The Gilded Gull\""),
                       "Rook points at a tavern sign that shows only a painted gull")
        XCTAssertEqual(PictureWords.clean("an old, faded sign reading \"The Rusty Anchor\""), "an old sign that shows only a painted anchor")
        XCTAssertEqual(PictureWords.clean("Rook points at a weathered tavern sign as Pip shouts from the dock"),
                       "Rook points at a blank, weathered tavern sign as Pip shouts from the dock")
        XCTAssertEqual(PictureWords.clean("an old map and the open pages of a book"), "a blank, old map and the blank, open pages of a book")
        XCTAssertEqual(PictureWords.clean("the tavern's sign creaks"), "the tavern's blank sign creaks")
        XCTAssertEqual(PictureWords.clean("a blank sign"), "a blank sign")
        XCTAssertEqual(PictureWords.clean("they board the ship at dawn"), "they board the ship at dawn")
        XCTAssertEqual(PictureWords.emblem("the Drowned Man Inn's sign"), "man")
        XCTAssertNil(PictureWords.emblem("the tavern's sign"))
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
