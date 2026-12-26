import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class SheetCheckRulesTests: XCTestCase {
    private func wants(_ look: String, age: Int? = nil) -> [String: String] {
        SheetCheckRules.wants(look: look, facts: AdultLooks.facts(look: look, age: age))
    }

    func testTheCheckIsToldWhatTheSheetShouldShow() {
        XCTAssertEqual(wants("An elf woman with a longbow and a green cloak.", age: 130), ["sex": "woman", "ears": "pointed", "ranged": "bow"])
        XCTAssertEqual(wants("A human man with a crossbow on his back.", age: 40), ["sex": "man", "ears": "round", "ranged": "crossbow"])
        XCTAssertEqual(wants("A woman with a pistol and a bow.", age: 40)["ranged"], nil, "two kinds: either may show")
        XCTAssertEqual(wants("A large grey tortoise with a mossy shell."), [:])
        XCTAssertEqual(wants("A girl in a yellow raincoat.", age: 8)["sex"], nil, "a child's sheet isn't judged by that")
        XCTAssertEqual(wants("A woman with an elbow guard.", age: 30), ["sex": "woman"])
        for plain in ["A woman with a red bow in her hair.", "A woman in a bow tie.", "A bow-legged woman.", "A woman holding a large bow in her hair."] {
            XCTAssertEqual(wants(plain, age: 30), ["sex": "woman"], plain)
        }
        XCTAssertEqual(wants("A woman with a bow over her shoulder.", age: 30)["ranged"], "bow")
        XCTAssertEqual(wants("A woman, a bow and a quiver of arrows.", age: 30)["ranged"], "bow")
        XCTAssertEqual(wants("A woman carrying a tall wooden bow.", age: 30)["ranged"], "bow")
        XCTAssertEqual(wants("A human woman in an elven cloak.", age: 30), ["sex": "woman", "ears": "round"])
        XCTAssertNil(wants("A woman in an elven cloak, an elf-made knife.", age: 30)["ears"])
        XCTAssertEqual(wants("An elven woman in grey.", age: 130)["ears"], "pointed")
        XCTAssertEqual(wants("A half-elf in grey.", age: 40)["ears"], "pointed")
    }

    func testItsAnswerIsReadAndAnythingElseCountsAsUnchecked() {
        func read(_ s: String) -> SheetCheckRules.Answer { SheetCheckRules.answer(JSON.parse(Data(s.utf8))) }
        XCTAssertEqual(read(#"{"state": "waiting", "faults": []}"#), .notYet)
        XCTAssertEqual(read(#"{"state": "checking", "faults": []}"#), .notYet)
        XCTAssertEqual(read(#"{"state": "done", "faults": []}"#), .faults([]))
        XCTAssertEqual(read(#"{"state": "done", "faults": ["tusks"]}"#), .faults(["tusks"]))
        XCTAssertEqual(read(#"{"state": "unchecked", "faults": []}"#), .unchecked)
        XCTAssertEqual(read(#"{"error": "not found"}"#), .unchecked)
        XCTAssertEqual(SheetCheckRules.answer(nil), .unchecked)
    }

    func testAFaultySheetIsPaintedAnewTwiceAndThenKept() {
        for mended in [false, true] {
            func after(_ done: Int) -> PictureCheckRules.Outcome {
                PictureCheckRules.outcome(writing: false, uneven: false, faulty: true, done: done, plate: false, person: true, mended: mended)
            }
            XCTAssertEqual(after(0), .repaint)
            XCTAssertEqual(after(1), .repaint, "an edit doesn't mend a body")
            XCTAssertEqual(after(2), .keep, "the look for faults may be wrong as well")
        }
    }

    func testSettingsSaysWhatIsMissing() {
        XCTAssertNil(SheetCheckRules.missing("ready"))
        XCTAssertNil(SheetCheckRules.missing(nil))
        for state in ["no ollama", "no model", "old"] { XCTAssertNotNil(SheetCheckRules.missing(state)) }
    }
}
