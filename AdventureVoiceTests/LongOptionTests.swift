import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// A player's long option: kept whole for the DM, shown as a short summary with the whole text a tap away.
final class LongOptionTests: XCTestCase {
    let kit = UUID(), sam = UUID()
    let long = "Climb up through the ventilation shaft while Sam keeps the guards talking about the cargo manifest, then drop into the control room and cut the power to the airlock before anyone notices we're gone."

    func round() -> PartyChoice {
        PartyChoice.start(turn: 1, options: [TurnOption(letter: "A", text: "Hide")], voters: [kit, sam],
                          limitMinutes: nil, hidden: false)
    }

    func testALongOptionIsKeptWhole() {
        var c = round()
        XCTAssertTrue(c.apply(.add(long), by: kit))
        let o = c.added(by: kit)!
        XCTAssertEqual(o.text, long, "nothing cut off")
        XCTAssertTrue(o.needsSummary)
        XCTAssertTrue(o.shown.count <= ChoiceOption.summaryOver, "until the summary is in, the row shows its opening")
    }

    func testTheSummaryShowsAndAnEditAsksForANewOne() {
        var c = round()
        c.apply(.add(long), by: kit)
        let id = c.added(by: kit)!.id
        XCTAssertTrue(c.setSummary("Sneak through the vents and cut the airlock power", for: id, of: long))
        XCTAssertEqual(c.option(id)?.shown, "Sneak through the vents and cut the airlock power")
        XCTAssertFalse(c.option(id)!.needsSummary)
        c.apply(.add(long + " Quietly."), by: kit)
        XCTAssertNil(c.option(id)?.summary, "a changed option is summed up again")
        XCTAssertFalse(c.setSummary("Old summary", for: id, of: long), "a summary of the old text isn't used")
    }

    func testTheDMGetsTheWholeText() {
        var c = round()
        c.apply(.add(long), by: kit)
        let id = c.added(by: kit)!.id
        c.setSummary("Sneak through the vents", for: id, of: long)
        c.apply(.vote(id), by: kit)
        c.apply(.vote(id), by: sam)
        XCTAssertTrue(c.message(name: { _ in "Kit" }, turns: [:]).contains(long))
        let row = c.result(name: { _ in "Kit" }, turns: [:]).rows.first { $0.full != nil }
        XCTAssertEqual(row?.text, "Sneak through the vents")
        XCTAssertEqual(row?.full, long)
    }

    func testShortOptionsStayAsWritten() {
        let o = ChoiceOption(id: "x", letter: "D", text: "Run for it")
        XCTAssertFalse(o.isLong)
        XCTAssertEqual(o.shown, "Run for it")
    }

    func testOpeningWords() {
        XCTAssertEqual(ChoiceOption.opening("Run. Then hide behind the crates and wait for the patrol to pass by before moving again."), "Run.")
        let cut = ChoiceOption.opening(long)
        XCTAssertTrue(cut.hasSuffix("…"))
        XCTAssertTrue(cut.count <= ChoiceOption.summaryOver)
        XCTAssertTrue(long.hasPrefix(String(cut.dropLast())))
    }

    func testCleaningClaudesReply() {
        XCTAssertEqual(ChoiceOption.cleanSummary("\"Sneak in through the vents\"\n"), "Sneak in through the vents")
        XCTAssertEqual(ChoiceOption.cleanSummary("**Summary:** Cut the power"), "Cut the power")
        XCTAssertNil(ChoiceOption.cleanSummary("  \n"))
    }
}
