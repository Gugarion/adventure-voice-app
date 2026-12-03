import XCTest

/// How the iPhone paints a character sheet: tall panels, the front first, the same face in every view.
final class SheetViewRulesTests: XCTestCase {
    func testPanelsAreTallAndTheSheetHoldsThreeSideBySide() {
        let p = SheetViewRules.panel
        XCTAssertGreaterThan(p.height, p.width)
        XCTAssertEqual(p.width % 16, 0)
        XCTAssertEqual(p.height % 16, 0)
        XCTAssertEqual(SheetViewRules.smallerPanel.width % 16, 0)
        XCTAssertEqual(SheetViewRules.smallerPanel.height % 16, 0)
        let sheet = SheetViewRules.sheetSize(panel: p)
        XCTAssertEqual(sheet.width, p.width * 3)
        XCTAssertEqual(sheet.height, p.height)
        XCTAssertEqual(SheetViewRules.offset(of: .front, panel: p), 0)
        XCTAssertEqual(SheetViewRules.offset(of: .profile, panel: p), p.width * 2)
    }

    func testFrontComesFirst() {
        XCTAssertEqual(SheetViewRules.View.allCases.first, .front)
        XCTAssertEqual(SheetViewRules.View.allCases.count, 3)
    }

    func testFrontPromptSaysWhatPictureOneIs() {
        let plain = SheetViewRules.frontPrompt(name: "Mira", look: "tall smuggler", style: "Ink", reference: .none)
        XCTAssertTrue(plain.hasPrefix("Ink. "))
        XCTAssertFalse(plain.contains("picture 1"))
        XCTAssertTrue(SheetViewRules.frontPrompt(name: "Mira", look: "tall smuggler", style: "Ink", reference: .photo)
            .contains("turn the person in picture 1 into Mira"))
        XCTAssertTrue(SheetViewRules.frontPrompt(name: "Mira", look: "older", style: "Ink", reference: .earlierSheet)
            .contains("now: older"))
    }

    func testLaterViewsCopyTheFrontWithEvenLight() {
        let p = SheetViewRules.viewPrompt(.profile, name: "Mira", look: "tall smuggler", style: "Ink")
        XCTAssertTrue(p.contains("same person as in picture 1"))
        XCTAssertTrue(p.contains("Identical face"))
        XCTAssertTrue(p.contains("side profile"))
        XCTAssertTrue(p.contains(SheetViewRules.lighting))
        XCTAssertTrue(p.contains("seven and a half heads"))
        XCTAssertTrue(CharacterPhotoRules.sheetLayout.contains(SheetViewRules.lighting))
    }
}
