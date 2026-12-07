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
    B) Cover Tomas with the crossbow
    [[Options: Tomas]]
    A) Sprint for the far side
    B) Hold the gap
    C) Shout a warning
    [[scene: two travellers on a swaying rope bridge, riders behind | cast: mira, tomas | place: gorge]]
    """

    func testEachPlayerGetsTheirOwn() {
        let t = TurnParser.parse(turn)
        XCTAssertEqual(t.body, "The bridge sways as the riders close in.")
        XCTAssertTrue(t.options.isEmpty)
        XCTAssertEqual(t.playerOptions.map(\.key), ["mira", "tomas"])
        XCTAssertEqual(t.playerOptions[0].options.map(\.letter), ["A", "B"])
        XCTAssertEqual(t.playerOptions[1].options.last?.text, "Shout a warning")
        XCTAssertEqual(t.scene?.cast, ["mira", "tomas"])
    }

    func testPicksByAnyOfTheirKeys() {
        let t = TurnParser.parse(turn)
        let ana = PartyPlayer(name: "Ana", character: "Mira Vale", characterKey: "mira")
        let bo = PartyPlayer(name: "Bo", character: "Tomas")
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
