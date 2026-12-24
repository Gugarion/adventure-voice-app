import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// Each player's own options in encounter and planning rounds. Names are made up.
final class PlayerOptionsTests: XCTestCase {
    private let turn = """
    The bridge sways as the riders close in.
    [[options: mira]]
    A) Cut the rope bridge
    B) Cover Edric with the crossbow
    [[Options: Edric]]
    A) Sprint for the far side
    B) Hold the gap
    C) Shout a warning
    [[scene: two travellers on a swaying rope bridge, riders behind | cast: mira, edric | place: gorge]]
    """

    func testEachPlayerGetsTheirOwn() {
        let t = TurnParser.parse(turn)
        XCTAssertEqual(t.body, "The bridge sways as the riders close in.")
        XCTAssertTrue(t.options.isEmpty)
        XCTAssertEqual(t.playerOptions.map(\.key), ["mira", "edric"])
        XCTAssertEqual(t.playerOptions[0].options.map(\.letter), ["A", "B"])
        XCTAssertEqual(t.playerOptions[1].options.last?.text, "Shout a warning")
        XCTAssertEqual(t.scene?.cast, ["mira", "edric"])
    }

    func testPicksByAnyOfTheirKeys() {
        let t = TurnParser.parse(turn)
        let ana = PartyPlayer(name: "Ana", character: "Mira Vale", characterKey: "mira")
        let bo = PartyPlayer(name: "Bo", character: "Edric")
        let cy = PartyPlayer(name: "Cy")
        XCTAssertEqual(t.options(for: ana.optionKeys).first?.text, "Cut the rope bridge")
        XCTAssertEqual(t.options(for: bo.optionKeys).count, 3)
        XCTAssertEqual(t.options(for: cy.optionKeys), [])           // none for them, and no shared set
        XCTAssertEqual(ana.optionKeys, ["mira", "mira vale", "mira", "ana"])
    }

    func testOldFormatStillWorks() {
        let t = TurnParser.parse("Pick one.\nA) Left\nB) Right\nC) Back")
        XCTAssertEqual(t.options.map(\.letter), ["A", "B", "C"])
        XCTAssertTrue(t.playerOptions.isEmpty)
        XCTAssertEqual(t.options(for: ["mira"]).count, 3)              // shared options for everyone
    }

    /// A set for everyone after one player's block: read as one list, the table would see that player's options as text.
    func testSharedOptionsAfterABlockAreNotThatPlayers() {
        let text = "Go.\n[[options: mira]]\nA) Cut the rope\nB) Hide\n\nA) Run\nB) Wait\nC) Shout"
        let t = TurnParser.parse(text)
        XCTAssertEqual(t.body, "Go.")
        XCTAssertEqual(t.options(for: ["mira"]).map(\.text), ["Cut the rope", "Hide"])
        XCTAssertEqual(t.options(for: ["edric"]).map(\.text), ["Run", "Wait", "Shout"])
        XCTAssertEqual(ApplyNow.withoutChoices(text).trimmingCharacters(in: .whitespacesAndNewlines), "Go.")
        // The next block starts afresh.
        let two = TurnParser.parse("Go.\n[[options: mira]]\nA) Cut\nB) Hide\n[[options: edric]]\nA) Run\nB) Wait")
        XCTAssertEqual(two.playerOptions.map(\.key), ["mira", "edric"])
        XCTAssertTrue(two.options.isEmpty)
    }

    func testBrokenBlockIsShownAsText() {
        let t = TurnParser.parse("Go.\n[[options: mira]]\nB) Only one")
        XCTAssertTrue(t.playerOptions.isEmpty)
        XCTAssertTrue(t.body.contains("B) Only one"))
        XCTAssertNil(TurnParser.optionsMarker("[[scene: a | cast: b]]"))
        XCTAssertEqual(TurnParser.optionsMarker("[[ options : Mira ]]"), "mira")
    }

    func testVoicePicksOnlyFromTheirOwnLetters() {
        XCTAssertEqual(VoiceCommand.parse("B", options: ["A", "B"]), .option("B"))
        XCTAssertEqual(VoiceCommand.parse("C", options: ["A", "B"]), .say("C"))
    }
}
