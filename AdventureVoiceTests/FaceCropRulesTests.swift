import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class FaceCropRulesTests: XCTestCase {
    /// A made-up sheet: flat grey with plain blocks for figures.
    private struct Sheet {
        let width = 1280, height = 832
        var rgba = [UInt8](repeating: 128, count: 1280 * 832 * 4)

        mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            for row in y..<min(height, y + h) { for column in x..<min(width, x + w) {
                let i = (row * width + column) * 4
                rgba[i] = 200; rgba[i + 1] = 40; rgba[i + 2] = 30
            } }
        }

        /// Three standing figures: a head 70 wide from y 100, a body 120 wide down to y 780. The front one's middle is x 240.
        static func threeViews() -> Sheet {
            var s = Sheet()
            for middle in [240, 640, 1040] {
                s.fill(middle - 35, 100, 70, 100)
                s.fill(middle - 60, 200, 120, 580)
            }
            return s
        }

        var face: SheetCropRules.Box? { FaceCropRules.face(rgba: rgba, width: width, height: height) }
    }

    /// The cut holds the whole head, is centred on it, and is square and inside the picture.
    private func check(_ box: SheetCropRules.Box, line: UInt = #line) {
        XCTAssertEqual(box.width, box.height, line: line)
        XCTAssertLessThanOrEqual(box.y, 104, line: line)
        XCTAssertGreaterThanOrEqual(box.y + box.height, 200, line: line)
        XCTAssertLessThan(box.height, 300, line: line)
        XCTAssertLessThanOrEqual(abs(box.x + box.width / 2 - 240), 24, line: line)
        XCTAssertTrue(box.x >= 0 && box.y >= 0 && box.x + box.width <= 1280 && box.y + box.height <= 832, line: line)
    }

    func testTheHeadOfTheFrontView() throws {
        check(try XCTUnwrap(Sheet.threeViews().face))
    }

    func testARaisedWingOrStaffIsNotTheHead() throws {
        var s = Sheet.threeViews()
        s.fill(100, 20, 24, 760)                 // a staff, taller than they are, held at arm's length
        s.fill(100, 300, 100, 20)
        check(try XCTUnwrap(s.face))
        var winged = Sheet.threeViews()
        winged.fill(340, 30, 60, 300)            // a wing raised above the head
        winged.fill(280, 300, 80, 30)
        check(try XCTUnwrap(winged.face))
    }

    func testViewsThatTouch() throws {
        var s = Sheet.threeViews()
        s.fill(280, 480, 720, 20)                // a long tail joins all three views
        check(try XCTUnwrap(s.face))
    }

    func testAHeadAtTheVeryTopStaysInsideThePicture() throws {
        var s = Sheet()
        s.fill(60, 0, 120, 830)
        let box = try XCTUnwrap(s.face)
        XCTAssertEqual(box.y, 0)
        XCTAssertGreaterThanOrEqual(box.x, 0)
    }

    func testNoFaceWithoutASheet() {
        XCTAssertNil(Sheet().face)
        var scene = Sheet()
        for y in stride(from: 0, to: 832, by: 8) {
            for x in 0..<1280 { for row in y..<y + 4 {
                let i = (row * 1280 + x) * 4
                scene.rgba[i] = UInt8(y % 200); scene.rgba[i + 2] = UInt8(255 - y % 200)
            } }
        }
        XCTAssertNil(scene.face)
        var mark = Sheet()
        mark.fill(100, 100, 50, 50)
        XCTAssertNil(mark.face)
    }

    // MARK: Whose faces show

    func testSpeakersInOrderWithoutTheOnesNobodyKnows() {
        let turn = TurnParser.parse("{tomas} \"Go.\"\n{stranger} \"Wait.\"\n{mira} \"Why?\"\n{tomas} \"Now.\"")
        XCTAssertEqual(SpeechLines.speakers(turn.speech, known: ["mira": "Mira", "tomas": "Tomas"]), ["tomas", "mira"])
        XCTAssertEqual(SpeechLines.speakers(turn.speech, known: [:]), [])
    }

    func testASpeakersPage() {
        let old = WorldCard(id: "npc-2", kind: "person", name: "Old Tomas", aliases: ["Tomás"], text: "")
        let cards = [WorldCard(id: "Mira", kind: "person", name: "Mira of the Fens", text: ""),
                     WorldCard(id: "inn-1", kind: "place", name: "Tomas", text: ""), old]
        XCTAssertEqual(SpeechLines.page(of: "mira", name: "Someone else", in: cards), "Mira")
        XCTAssertEqual(SpeechLines.page(of: "tomas", name: "Tomas", in: cards), "npc-2")
        let young = WorldCard(id: "npc-3", kind: "person", name: "Tomas", text: "")
        XCTAssertEqual(SpeechLines.page(of: "tomas", name: "Tomas", in: cards + [young]), "npc-3", "their own name before a nickname")
        XCTAssertNil(SpeechLines.page(of: "pell", name: "Pell", in: cards))
    }

    func testAPictureFromAnOlderHostHasNoSheet() throws {
        let old = try JSONDecoder().decode(TablePicture.self, from: Data(#"{"id":"p1","key":"mira","name":"Mira"}"#.utf8))
        XCTAssertNil(old.sheet)
    }

    func testOnlyACharactersOwnSheetGivesAFace() {
        func look(_ kind: String, sheet: Bool?) -> VisualEntry {
            var e = VisualEntry(key: "mira", kind: kind, name: "Mira", look: "A tall woman.")
            e.referenceImage = "mira.png"
            e.sheet = sheet
            return e
        }
        XCTAssertEqual(look("character", sheet: true).faceSheet, "mira.png")
        XCTAssertNil(look("character", sheet: nil).faceSheet)
        XCTAssertNil(look("place", sheet: true).faceSheet)
    }
}
