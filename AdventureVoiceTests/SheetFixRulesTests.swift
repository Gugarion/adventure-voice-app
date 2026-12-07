import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Fixing one detail on a reference sheet: the edit's wording, the asking model's answer, sizes and drafts.
final class SheetFixRulesTests: XCTestCase {
    func testACharacterFixNamesEveryViewAndKeepsTheRest() {
        let p = SheetFixRules.prompt(edit: "remove the grey surcoat", character: true)
        XCTAssertTrue(p.hasPrefix("Edit picture 1, a character sheet"))
        XCTAssertTrue(p.contains("Remove the grey surcoat."))                        // a sentence of its own
        XCTAssertTrue(p.contains("every view"))                                     // one view only, without it
        XCTAssertTrue(p.contains("Everything the edit doesn't mention stays exactly as it is"))
        XCTAssertFalse(p.contains("hair"))                                          // kept hair blocked a hair change in one view
        let place = SheetFixRules.prompt(edit: "Remove the moss.", character: false)
        XCTAssertTrue(place.contains("both views"))
        XCTAssertFalse(place.contains("Remove the moss.."))
    }

    func testADesignEditNamesOnlyThatPartAndNotTheDesign() {
        let edit = SheetFixRules.designEdit(look: "A silver stag's head on dark blue", form: .emblem, on: nil, entryKind: "character") ?? ""
        XCTAssertTrue(edit.hasPrefix("Change only the emblem on the chest of their clothing so it now shows a silver stag's head on dark blue."))
        XCTAssertTrue(edit.contains("keeps its own colours"))
        let banner = SheetFixRules.designEdit(look: "a stag", form: .emblem, on: nil, entryKind: "place") ?? ""
        XCTAssertTrue(banner.contains("one banner over the main entrance"))
        XCTAssertNil(SheetFixRules.designEdit(look: "slate roofs", form: .building, on: nil, entryKind: "character"))
        XCTAssertNotNil(SheetFixRules.designEdit(look: "slate roofs", form: .building, on: nil, entryKind: "place"))
    }

    func testADesignChangeAsksForBothLooks() {
        let r = SheetFixRules.designRequest(was: "A rearing lion in gold on black.", now: "A silver stag's head on dark blue",
                                            form: .emblem, on: nil, entryKind: "character")
        XCTAssertTrue(r.hasPrefix("The emblem on the chest of their clothing changes from a rearing lion in gold on black to a silver stag's head on dark blue. "))
    }

    func testTheAskersAnswerGivesTheEditAndTheLook() {
        let reply = "Here you go:\n{\"edit\": \"Remove the gold lion emblem on the lower half of the tabard.\", \"look\": \"Look: black coat over a grey tabard with one emblem on the chest\"}"
        let r = SheetFixRules.parse(reply, change: "remove the second sigil", look: "old look")
        XCTAssertEqual(r.edit, "Remove the gold lion emblem on the lower half of the tabard.")
        XCTAssertEqual(r.look, "black coat over a grey tabard with one emblem on the chest")
    }

    func testWithoutAnAnswerThePlayersWordsAreTheEdit() {
        let r = SheetFixRules.parse("sorry", change: "  darker skin ", look: "fair skin")
        XCTAssertEqual(r.edit, "darker skin")
        XCTAssertEqual(r.look, "fair skin")
        let empty = SheetFixRules.parse("{\"edit\": \"\", \"look\": \"\"}", change: "brown boots", look: "black boots")
        XCTAssertEqual(empty.edit, "brown boots")
        XCTAssertEqual(empty.look, "black boots")
    }

    func testAFixKeepsTheSheetsShape() {
        let pc = SheetFixRules.size(width: 1280, height: 832, pixels: 1280 * 832)
        XCTAssertEqual(pc.width, 1280); XCTAssertEqual(pc.height, 832)
        let fromPhone = SheetFixRules.size(width: 1248, height: 832, pixels: 1280 * 832)     // a sheet the iPhone painted
        XCTAssertEqual(fromPhone.width % 16, 0); XCTAssertEqual(fromPhone.height % 16, 0)
        XCTAssertEqual(Double(fromPhone.width) / Double(fromPhone.height), 1248.0 / 832.0, accuracy: 0.03)
    }

    func testDraftsStayOnTheHostsPhone() {
        XCTAssertFalse(CloudRules.syncs("story/art/" + SheetFixRules.draftPrefix + "x.png"))
        XCTAssertFalse(CloudRules.syncs("story/" + SheetFixRules.draftsFile))
        XCTAssertTrue(CloudRules.syncs("story/art/sheet-x.png"))
    }
}
