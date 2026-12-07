import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

final class StatusStripTests: XCTestCase {
    func testMostUrgentFirstAndStable() {
        let items: [(String, StatusRank)] = [("paint", .painting), ("note1", .notice), ("err", .error), ("note2", .notice)]
        let out = StatusStripRules.ordered(items) { $0.1 }.map(\.0)
        XCTAssertEqual(out, ["err", "note1", "note2", "paint"])
    }

    func testOneLineUntilOpened() {
        XCTAssertEqual(StatusStripRules.shown(3, expanded: false), 1)
        XCTAssertEqual(StatusStripRules.shown(3, expanded: true), 3)
        XCTAssertEqual(StatusStripRules.shown(0, expanded: false), 0)
        XCTAssertEqual(StatusStripRules.moreLabel(total: 3, expanded: false), "2 more")
        XCTAssertEqual(StatusStripRules.moreLabel(total: 3, expanded: true), "Show less")
        XCTAssertNil(StatusStripRules.moreLabel(total: 1, expanded: false))
    }
}

final class PickedOptionTests: XCTestCase {
    func testFindsThePickedOption() {
        let options = [TurnOption(letter: "A", text: "Hide"), TurnOption(letter: "B", text: "Run")]
        XCTAssertEqual(TurnOption.picked(options, reply: "B) Run")?.letter, "B")
        XCTAssertEqual(TurnOption.picked(options, reply: "Ana: A) Hide")?.letter, "A")
        XCTAssertNil(TurnOption.picked(options, reply: "I climb the wall"))
    }
}
